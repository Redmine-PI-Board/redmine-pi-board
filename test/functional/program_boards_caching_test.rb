require_relative '../support/pi_board_backlog_board'

# PB-907 (finding of PB-1003): the grid, the plan check and the feature panel are
# cached, so only the first board that refreshes after a change renders them, and
# nobody ever sees stale or someone else's HTML. Caching is off in Redmine's test environment, so these
# tests switch it on with a memory store of their own.
class ProgramBoardsCachingTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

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

  # The cards rendered (not taken from the cache) while the grid is loaded.
  def rendered_cards(board)
    cards = 0
    counter = ->(*, payload) { cards += 1 if payload[:identifier].to_s.end_with?('_card.html.erb') }
    ActiveSupport::Notifications.subscribed(counter, 'render_partial.action_view') do
      ActiveSupport::Notifications.subscribed(->(*, payload) { cards += payload[:count].to_i - payload[:cache_hits].to_i },
                                              'render_collection.action_view') do
        get :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
      end
    end
    assert_response :success
    cards
  end

  def test_an_unchanged_grid_comes_from_the_cache
    with_backlog_board do |board|
      3.times { board.task(iteration: 1, team: 'Alpha') }

      assert_operator rendered_cards(board), :>=, 3
      assert_equal 0, rendered_cards(board)
    end
  end

  def test_a_change_renders_the_grid_again_with_the_new_state
    with_backlog_board do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 1, team: 'Alpha')
      rendered_cards(board)
      first.reload.update!(subject: 'Renamed in Redmine')

      assert_equal 2, rendered_cards(board)
      assert_includes response.body, 'Renamed in Redmine'

      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      rendered_cards(board)
      card = ".pi-card[data-issue-id='#{second.id}']"
      # A warning or, with PB-608, the orange caution: either way the card shows the new dependency.
      assert_select "#{card} .pi-card__icon--warning, #{card} .pi-card__icon--caution", 1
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
      selector = ".pi-card[data-issue-id='#{card.id}'] [data-predecessors='1']"

      @request.session[:user_id] = owner.id
      get :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
      assert_select selector, 1

      @request.session[:user_id] = other.id
      get :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
      assert_select selector, 0
    end
  end

  def test_users_with_other_permissions_never_get_each_others_grid
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      rendered_cards(board)
      assert_select '.pi-card[draggable=true]', 1

      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id
      get :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.pi-card[draggable=true]', 0
      assert_select '.pi-card', 1
    end
  end

  def test_the_plan_check_and_the_feature_panel_come_from_the_cache_until_a_change
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      params = { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
      get :plan_check, params: params
      get :features, params: params

      PiBoardPlanCheck.any_instance.expects(:findings).never
      PiBoardFeatures.any_instance.expects(:entries).never
      get :plan_check, params: params
      get :features, params: params
      assert_response :success

      PiBoardPlanCheck.any_instance.unstub(:findings)
      task.reload.update!(estimated_hours: nil)
      get :plan_check, params: params
      assert_select 'h4.pi-plan-check__check', text: /Tasks without estimate/
    end
  end

  def test_a_refresh_brings_the_feature_panel_and_the_plan_check_along
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      board.task(subject: 'Lonely task')

      get :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_response :success
      assert_match %r{<template id="pi-board-features-fresh">.*Gipfeli app.*</template>}m, response.body
      assert_match %r{<template id="pi-board-plan-check-fresh">.*Lonely task.*</template>}m, response.body
    end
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
      waited = []
      @controller.singleton_class.define_method(:read_fragment) do |name, options = nil|
        waited << name
        waited.size > 2 ? '<p id="from-the-other-request"></p>'.html_safe : nil # … and has written its result meanwhile
      end

      get :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_response :success
      assert_not_empty locks
      assert_select '#from-the-other-request', 3 # the grid, the feature panel and the plan check
      assert_select '.pi-card', 0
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
