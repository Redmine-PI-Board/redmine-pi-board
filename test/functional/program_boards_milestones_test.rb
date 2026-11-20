require_relative '../support/pi_board_backlog_board'

class ProgramBoardsMilestonesTest < Redmine::ControllerTest
  tests ProgramBoardsController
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

  def with_types(board, &block)
    values = board.settings.merge('release_type_field_id' => type_field.id.to_s, 'release_types' => ['Feature release'])
    with_settings(plugin_redmine_pi_board: values, &block)
  end

  def params(board) = { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

  def test_a_release_is_shown_in_the_column_of_its_iteration
    with_backlog_board do |board|
      version = release(board, 'Release 1', 2)

      with_types(board) { get :show, params: params(board) }

      cells = css_select('.pi-board__milestones')
      assert_equal board.pi.iterations.size, cells.size
      assert_includes cells[1].text, 'Release 1'
      assert_select ".pi-milestone[href='/versions/#{version.id}']", 1
    end
  end

  def test_the_row_is_above_the_teams
    with_backlog_board do |board|
      release(board, 'Release 1', 1)

      with_types(board) { get :show, params: params(board) }

      classes = css_select('#pi-board > *').map { |node| node['class'].to_s.split }
      row = classes.index { |names| names.include?('pi-board__milestones-label') }
      team = classes.index { |names| names.include?('pi-board__team') || names.include?('pi-board__team-header') }
      assert row && team && row < team
    end
  end

  def test_without_the_setting_there_is_no_row
    with_backlog_board do |board|
      release(board, 'Release 1', 1)

      get :show, params: params(board)

      assert_select '.pi-board__milestones-label', 0
    end
  end

  def test_without_a_milestone_in_the_pi_there_is_no_row
    with_backlog_board do |board|
      release(board, 'Increment', 1, 'Product Increment')

      with_types(board) { get :show, params: params(board) }

      assert_select '.pi-board__milestones-label', 0
    end
  end

  def test_the_row_is_display_only
    with_backlog_board do |board|
      release(board, 'Release 1', 1)

      with_types(board) { get :show, params: params(board) }

      assert_select '.pi-board__milestones [draggable], .pi-board__milestones [data-drop-target]', 0
    end
  end

  def test_the_refreshed_grid_has_the_row
    with_backlog_board do |board|
      release(board, 'Release 1', 1)

      with_types(board) { get :grid, params: params(board) }

      assert_response :success
      assert_select '.pi-board__milestones .pi-milestone', text: /Release 1/
    end
  end
end
