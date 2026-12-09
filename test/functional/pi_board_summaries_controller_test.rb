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
      assert_select ".pi-summary__cell a.pi-summary__feature[href='/issues/#{feature.id}']", text: "##{feature.id} Gipfeli app"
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

  # The products and the partly done features are part of the address.
  def test_the_address_chooses_the_products_and_shows_partly_done_features
    with_backlog_board do |board|
      product = Project.generate_with_parent!(board.project, name: 'Zebra app')
      product.trackers = board.project.trackers
      product.enable_module!(:program_board)
      partly = board.feature(subject: 'Half baked')
      close(board.task(parent: partly), Date.new(2026, 11, 4))
      board.task(parent: partly)
      board.feature.update_column(:project_id, product.id)

      get :show, params: params(board)
      assert_select '.pi-summary__label a', 2
      assert_select '.pi-summary__feature', 0
      assert_select '#pi-summary-products .pi-menu__count', text: 'all'
      assert_select '#pi-summary-partly:not([checked])', 1

      get :show, params: params(board).merge(products: [board.project.identifier], partly: '1')
      assert_select '.pi-summary__label a', 1
      assert_select '.pi-summary__label a', text: board.project.name
      assert_select "#pi-summary-products input[name='products[]'][value=?][checked]", board.project.identifier
      assert_select '#pi-summary-products .pi-menu__count', text: '1 of 2'
      assert_select '#pi-summary-partly[checked]', 1
      assert_select ".pi-summary__feature--partly[href='/issues/#{partly.id}']", text: /Half baked/ do
        assert_select '.pi-summary__progress', text: '1 of 2 tasks done, not planned'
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

      assert_select 'a.pi-summary__release:not(.pi-summary__release--end)', text: /\u2691\s*Early/
      assert_select 'a.pi-summary__release.pi-summary__release--end', text: /Late\s*\u2691/
    end
  end
end
