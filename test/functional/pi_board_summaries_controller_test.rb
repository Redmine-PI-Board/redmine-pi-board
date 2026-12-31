# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The summary board page.
class PiBoardSummariesControllerTest < Redmine::ControllerTest
  tests PiBoardSummariesController
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board) = { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

  def close(task, on)
    task.update_columns(status_id: IssueStatus.where(is_closed: true).first.id, closed_on: on.to_time.change(hour: 12))
  end

  def test_shows_products_as_rows_and_iterations_on_a_time_axis
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      close(board.task(parent: feature), Date.new(2026, 11, 20))

      get :show, params: params(board)

      assert_response :success
      assert_select '.pi-summary[style*="--pi-summary-columns: 12fr 14fr"]', 1
      assert_select '.pi-summary__header strong', text: '2026-PI4-I1'
      assert_select '.pi-summary__label a', text: board.project.name
      assert_select ".pi-summary__cell a.pi-summary__feature[href='/issues/#{feature.id}']", text: "##{feature.id} Gipfeli app Completed"
    end
  end

  # Screen readers read it as a table: every header and cell is in a row.
  def test_the_summary_is_a_table_of_rows
    with_backlog_board do |board|
      close(board.task(parent: board.feature), Date.new(2026, 11, 20))

      get :show, params: params(board)

      assert_select '[role=table] > [role=row]', 3
      assert_select '[role=table] > :not([role=row])', 0
      assert_select '[role=row] > [role=columnheader]', 3
      assert_select '[role=row] > [role=rowheader]', 2
    end
  end

  def test_without_done_features_the_notice_is_outside_the_table
    with_backlog_board do |board|
      get :show, params: params(board)

      assert_select '.pi-summary__empty', 1
      assert_select '[role=table] .pi-summary__empty', 0
    end
  end

  def test_the_page_is_read_only
    with_backlog_board do |board|
      get :show, params: params(board)

      assert_select '#content form', 1              # the PI selector, a GET form
      assert_select '#content form[method=get]', 1
      assert_select '#content button', 0
    end
  end

  def test_needs_the_permission_to_view_the_board
    with_backlog_board do |board|
      @request.session[:user_id] = board.user_with(:view_issues).id

      get :show, params: params(board)

      assert_response :forbidden
    end
  end

  def test_shows_only_features_the_user_may_see
    with_backlog_board do |board|
      hidden = board.feature(subject: 'Secret')
      hidden.update_column(:is_private, true)
      close(board.task(parent: hidden), Date.new(2026, 11, 4))
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      get :show, params: params(board)

      assert_response :success
      assert_select '.pi-summary__feature', 0
    end
  end

  # The products are part of the address. So was a switch for partly done features (partly=1), and pages with it are
  # bookmarked: they show the same page as without it.
  def test_the_address_chooses_the_products_and_an_old_one_still_works
    with_backlog_board do |board|
      product = Project.generate_with_parent!(board.project, name: 'Zebra app')
      product.trackers = board.project.trackers
      product.enable_module!(:program_board)
      planned = board.feature(subject: 'Half baked')
      close(board.task(parent: planned), Date.new(2026, 11, 4))
      board.task(parent: planned)
      Issue.where(id: board.feature.id).update_all(project_id: product.id)

      get :show, params: params(board)
      assert_select '.pi-summary__label a', 2
      assert_select '.pi-summary__feature', 2
      assert_select '#pi-summary-products .pi-menu__count', text: 'all'

      get :show, params: params(board).merge(products: [board.project.identifier], partly: '1')
      assert_select '.pi-summary__label a', 1
      assert_select '.pi-summary__label a', text: board.project.name
      assert_select "#pi-summary-products input[name='products[]'][value=?][checked]", board.project.identifier
      assert_select '#pi-summary-products .pi-menu__count', text: '1 of 2'
      assert_select '[name=partly]', 0
      assert_select ".pi-summary__feature--planned[href='/issues/#{planned.id}']", text: /Half baked/ do
        assert_select '.pi-summary__state', text: 'Planned, 1 of 2 tasks done, 1 task without an iteration'
      end
    end
  end

  # Whatever has no place in the iterations stands in a column of its own, which is there only then, and says why.
  def test_a_feature_outside_the_iterations_says_why
    with_backlog_board do |board|
      close(board.task(parent: board.feature(subject: 'In time')), Date.new(2026, 11, 4))
      get :show, params: params(board)
      assert_select '[role=columnheader]', 3

      close(board.task(parent: board.feature(subject: 'Late')), Date.new(2026, 12, 15))
      close(board.feature(subject: 'Given up'), Date.new(2026, 12, 15))
      board.feature(subject: 'Empty')
      later = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::OTHER_PI}-I1", status: 'open', effective_date: Date.new(2027, 1, 15))
      Issue.where(id: board.task(parent: board.feature(subject: 'Next')).id).update_all(fixed_version_id: later.id)

      get :show, params: params(board)
      assert_select '[role=columnheader]', 4
      assert_select '.pi-summary__header:last-child', text: 'Not in these iterations'
      said = css_select('[role=row]').last.css('.pi-summary__cell').last.css('.pi-summary__state').map(&:text)
      assert_equal ['Completed, last task done on 12/15/2026', 'Completed, no tasks, closed on 12/15/2026',
                    'Planned, no tasks', 'Planned, 0 of 1 tasks done, last task in 2026-PI5-I1'], said
    end
  end

  def test_features_with_a_hidden_status_are_counted_but_not_shown
    with_backlog_board do |board|
      board.feature(subject: 'Idea')
      planned = board.feature(subject: 'Next up')
      Issue.where(id: planned.id).update_all(status_id: 2)

      with_board_settings(board, { 'feature_states' => { '1' => 'hidden' } }) { get :show, params: params(board) }

      assert_select '.pi-summary__feature', 1
      assert_select '.pi-summary__feature--planned', text: /Next up/
      assert_select '#content p.info', text: 'PI-Features not shown because of their status: 1 (New).'
    end
  end

  # Neither their number nor their statuses: a private feature is not told in the line below the table either.
  def test_features_the_user_may_not_see_are_not_counted_and_their_statuses_not_named
    with_backlog_board do |board|
      board.feature
      Issue.where(id: board.feature.id).update_all(is_private: true, status_id: 3)
      told = lambda do |user_id|
        @request.session[:user_id] = user_id
        get :show, params: params(board)
        css_select('#content p.info').last.text
      end

      with_board_settings(board, { 'feature_states' => { '1' => 'hidden', '3' => 'hidden' } }) do
        assert_equal 'PI-Features not shown because of their status: 1 (New).', told.call(board.user_with(:view_issues, :view_program_board).id)
        assert_equal 'PI-Features not shown because of their status: 2 (New, Resolved).', told.call(1)
      end
    end
  end

  # A release in the second half of its iteration reads to the left of its date, so a release at the end of
  # the PI stays on the page; one in the first half reads to the right.
  def test_a_release_late_in_its_iteration_reads_to_the_left
    with_backlog_board do |board|
      field = VersionCustomField.create!(name: 'Type', field_format: 'list', possible_values: ['Feature release'])
      { 'Early' => board.pi.iterations[0].start_date, 'Late' => board.pi.iterations[1].end_date }.each do |name, date|
        version = Version.new(project: board.project, name: name, status: 'open', effective_date: date)
        version.custom_field_values = { field.id.to_s => 'Feature release' }
        version.save!
      end
      settings = board.settings.merge('release_type_field_id' => field.id.to_s, 'release_types' => ['Feature release'])

      with_settings(plugin_redmine_pi_board: settings) { get :show, params: params(board) }

      assert_select 'a.pi-summary__release:not(.pi-summary__release--end)', text: /\u2690[[:space:]]Early \(planned\)/
      assert_select 'a.pi-summary__release.pi-summary__release--end', text: /Late \(planned\)[[:space:]]\u2690/

      Version.find_by!(name: 'Early').update!(status: 'closed')
      with_settings(plugin_redmine_pi_board: settings) { get :show, params: params(board) }

      assert_select 'a.pi-summary__release--achieved', text: /\u2691[[:space:]]Early \(achieved\)/
    end
  end
end
