require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

# PB-907 (finding of PB-1003): the grid's data (PB-908) with the plan check and the
# feature panel is cached, so only the first board that refreshes after a change
# renders it, and nobody ever sees stale data or someone else's. Caching is off in Redmine's test environment, so these
# tests switch it on with a memory store of their own.
class ProgramBoardsCachingTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardDataSupport

  def setup
    @request.session[:user_id] = 1
    @caching, @store = ProgramBoardsController.perform_caching, ProgramBoardsController.cache_store
    store = ActiveSupport::Cache::MemoryStore.new
    ProgramBoardsController.perform_caching = true
    ProgramBoardsController.cache_store = store
  end

  def teardown
    ProgramBoardsController.perform_caching = @caching
    ProgramBoardsController.cache_store = @store
  end

  def get_grid(board)
    get :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
    assert_response :success
  end

  # How often the grid's data was rendered (not taken from the cache) while it was loaded.
  def renders(board)
    writes = 0
    counter = ->(*, payload) { writes += 1 if payload[:key].to_s.include?('pi_board/grid') }
    ActiveSupport::Notifications.subscribed(counter, 'write_fragment.action_controller') { get_grid(board) }
    writes
  end

  def test_an_unchanged_grid_comes_from_the_cache
    with_backlog_board do |board|
      3.times { board.task(iteration: 1, team: 'Alpha') }

      assert_equal 1, renders(board)
      assert_equal 0, renders(board)
      assert_equal 3, grid_card_ids.size
    end
  end

  def test_a_change_renders_the_grid_again_with_the_new_state
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 1, team: 'Alpha')
      renders(board)
      first.reload.update!(subject: 'Renamed in Redmine')

      assert_equal 1, renders(board)
      assert_equal 'Renamed in Redmine', card_data(first)['subject']

      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      assert_equal 1, renders(board)
      assert_equal 1, card_data(second)['dependencies']['predecessors']
    end
  end

  # Redmine shows a private issue only to its author and assignee (and to roles
  # that see all issues), and two users with the same role see the same cards
  # then, so the stamp cannot tell them apart: a private issue that is only the
  # predecessor of a card must still not reach the other user.
  def test_a_private_predecessor_never_reaches_another_user_with_the_same_role
    with_backlog_board do |board|
      owner, other = private_card_users(board)
      card = private_predecessor_card(board, owner)

      @request.session[:user_id] = owner.id
      get_grid(board)
      assert_equal 1, board_data.dig('cards', card.id.to_s, 'dependencies', 'predecessors')

      @request.session[:user_id] = other.id
      get_grid(board)
      assert_equal 0, board_data.dig('cards', card.id.to_s, 'dependencies', 'predecessors').to_i
    end
  end

  def test_users_with_other_permissions_never_get_each_others_grid
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      renders(board)
      assert card_url('move', task)

      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id
      get_grid(board)

      assert_nil card_url('move', task)
      assert_not board_data['editable']
      assert_equal [task.id], grid_card_ids
    end
  end

  # PB-908: a role that loses "Edit program board" sees no drag and drop at the
  # next refresh, although no card changed (the endpoints refuse it either way).
  def test_a_changed_role_gets_fresh_data
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      role = Role.generate!(permissions: %i[view_issues view_program_board edit_program_board])
      user = User.generate!
      User.add_to_project(user, board.project, role)
      @request.session[:user_id] = user.id
      renders(board)
      assert card_url('move', task)

      role.remove_permission!(:edit_program_board)
      get_grid(board)

      assert_nil card_url('move', task)
    end
  end

  def test_the_plan_check_and_the_feature_panel_come_from_the_cache_until_a_change
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      get_grid(board)

      PiBoardPlanCheck.any_instance.expects(:findings).never
      PiBoardFeatures.any_instance.expects(:entries).never
      get_grid(board)

      PiBoardPlanCheck.any_instance.unstub(:findings)
      PiBoardFeatures.any_instance.unstub(:entries)
      task.reload.update!(estimated_hours: nil)
      get_grid(board)
      assert_select panel('plan_check'), 'h4.pi-plan-check__check', text: /Tasks without estimate/
    end
  end

  def test_a_refresh_brings_the_feature_panel_and_the_plan_check_along
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      board.task(subject: 'Lonely task')

      get_grid(board)

      assert_includes board_data['panels']['features'], 'Gipfeli app'
      assert_includes board_data['panels']['plan_check'], 'Lonely task'
    end
  end

  # PB-908: after a change the job renders the data of the views that were open,
  # under the same key as the board's refresh, which then finds it in the cache.
  def test_the_refresh_finds_the_data_the_pre_render_wrote
    adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test # Redmine's tests run jobs inline, without a background
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      renders(board)                                   # the board was open
      task.reload.update!(subject: 'Changed meanwhile') # schedules the pre-render

      PiBoardPrerenderJob.perform_now(board.project.id)

      assert_equal 0, renders(board)
      assert_equal 'Changed meanwhile', card_data(task)['subject']
    end
  ensure
    ActiveJob::Base.queue_adapter = adapter
  end

  # Several boards that refresh at the same moment after a change: one renders, the
  # others take its result instead of rendering it again.
  def test_a_board_waits_for_another_one_rendering_the_same_grid
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      store = ProgramBoardsController.cache_store
      locks = []
      store.singleton_class.prepend(Module.new do
        define_method(:write) do |key, value, **options|
          if options[:unless_exist] && key.to_s.include?('pi_board/rendering')
            locks << key
            next false # another request holds the lock …
          end
          super(key, value, **options)
        end
      end)
      reads = []
      @controller.singleton_class.define_method(:read_fragment) do |name, options = nil|
        reads << name
        reads.size > 1 ? '{"from_the_other_request":true}'.html_safe : nil # … and has written its result meanwhile
      end

      get_grid(board)

      assert_not_empty locks
      assert_equal({ 'from_the_other_request' => true }, JSON.parse(response.body))
    end
  end

  private

  # Two users with the same role, which sees all public issues and the private
  # ones of the user (Redmine's default visibility).
  def private_card_users(board)
    role = Role.generate!(permissions: %i[view_issues view_program_board], issues_visibility: 'default')
    Array.new(2) { User.generate!.tap { |user| User.add_to_project(user, board.project, role) } }
  end

  # A card whose only predecessor is a closed private task of the assignee,
  # which is no card itself.
  def private_predecessor_card(board, assignee)
    card = board.task(iteration: 1, team: 'Alpha')
    predecessor = board.task(closed: true, assignee: assignee).tap { |task| task.update_column(:is_private, true) }
    IssueRelation.create!(issue_from: predecessor, issue_to: card, relation_type: 'precedes')
    card
  end
end
