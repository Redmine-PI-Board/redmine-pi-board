# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

class ProgramBoardsMilestonesTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardDataSupport
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def type_field
    @type_field ||= VersionCustomField.create!(name: 'Type', field_format: 'list',
                                               possible_values: ['Feature release', 'Product Increment'])
  end

  def release(board, name, number, type = 'Feature release')
    version = Version.new(project: board.project, name: name, status: 'open',
                          effective_date: board.pi.iterations[number - 1].start_date)
    version.custom_field_values = { type_field.id.to_s => type }
    version.save!
    version
  end

  def with_types(board, &)
    values = board.settings.merge('release_type_field_id' => type_field.id.to_s, 'release_types' => ['Feature release'])
    with_settings(plugin_redmine_pi_board: values, &)
  end

  def params(board) = { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

  def test_a_release_is_shown_in_the_column_of_its_iteration
    with_backlog_board do |board|
      version = release(board, 'Release 1', 2)

      with_types(board) { get :show, params: params(board) }

      columns = board_data['milestones']
      assert_equal board.pi.iterations.size, columns.size
      assert_empty columns[0]
      assert_equal [['Release 1', "/versions/#{version.id}"]], columns[1].map { |m| m.values_at('name', 'url') }
    end
  end

  # Where the row is drawn and that it takes no drops is tested in test/system.
  def test_a_release_is_display_only
    with_backlog_board do |board|
      release(board, 'Release 1', 1)

      with_types(board) { get :show, params: params(board) }

      assert_equal %w[name title url], board_data['milestones'][0][0].keys.sort
    end
  end

  def test_without_the_setting_there_is_no_row
    with_backlog_board do |board|
      release(board, 'Release 1', 1)

      get :show, params: params(board)

      assert_nil board_data['milestones']
    end
  end

  def test_without_a_milestone_in_the_pi_there_is_no_row
    with_backlog_board do |board|
      release(board, 'Increment', 1, 'Product Increment')

      with_types(board) { get :show, params: params(board) }

      assert_nil board_data['milestones']
    end
  end

  def test_the_refreshed_grid_has_the_row
    with_backlog_board do |board|
      release(board, 'Release 1', 1)

      with_types(board) { get :grid, params: params(board) }

      assert_response :success
      assert_equal ['Release 1'], board_data['milestones'][0].pluck('name')
    end
  end
end
