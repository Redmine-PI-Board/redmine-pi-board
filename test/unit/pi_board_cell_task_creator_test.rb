# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# A task created in a cell of the board.
class PiBoardCellTaskCreatorTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def creator(board, user = User.current) = PiBoardTaskCreator.new(board.context, user)
  def team(board, name) = board.context.teams.find { |candidate| candidate.name == name }

  def create(board, feature, **)
    defaults = { subject: 'Login', days: '2', assignee: board.member, team: team(board, 'Alpha'),
                 iteration: board.pi.iterations.first }
    creator(board).create_in_cell(feature, **defaults, **)
  end

  def test_creates_a_task_under_the_feature_with_team_iteration_person_and_estimate
    with_backlog_board do |board|
      feature = board.feature
      person = board.member
      result = create(board, feature, assignee: person, description: 'Details')

      assert_empty result.errors
      task = result.issue.reload
      assert_equal feature.id, task.parent_id
      assert_equal 'Login', task.subject
      assert_equal 'Details', task.description
      assert_in_delta 16.0, task.estimated_hours
      assert_equal person.id, task.assigned_to_id
      assert_equal board.version(1).id, task.fixed_version_id
      assert_equal 'Alpha', board.context.team_for(task)&.name
      assert_equal User.current.id, task.author_id
    end
  end

  def test_the_task_can_be_left_unplanned_and_without_a_team
    with_backlog_board do |board|
      result = create(board, board.feature, team: nil, iteration: nil)

      assert_empty result.errors
      assert_nil result.issue.reload.fixed_version_id
    end
  end

  # With subprojects as teams the row decides the project, not the feature: "No team" is the board's own project.
  def test_with_subprojects_as_teams_the_task_goes_to_the_project_of_its_row
    with_backlog_board do |board|
      subproject = Project.generate_with_parent!(board.project, inherit_members: true)
      subproject.trackers = board.project.trackers
      feature = board.feature
      with_settings(plugin_redmine_pi_board: board.settings.merge('team_source' => 'subprojects')) do
        team = board.context.teams.sole

        in_team = create(board, feature, team: team, iteration: nil).issue
        without_team = create(board, feature, team: nil, iteration: nil).issue

        assert_equal subproject, in_team.reload.project
        assert_equal board.project, without_team.reload.project
        assert_equal [feature.id, feature.id], [in_team.parent_id, without_team.parent_id]
      end
    end
  end

  def test_the_creating_is_a_normal_issue_change_with_the_user_as_author_in_the_history
    with_backlog_board do |board|
      result = create(board, board.feature)

      assert_equal User.current.id, result.issue.reload.journals.first&.user_id || result.issue.author_id
    end
  end

  def test_missing_fields_are_named_by_field_and_nothing_is_created
    with_backlog_board do |board|
      assert_no_difference 'Issue.count' do
        result = creator(board).create_in_cell(nil, subject: ' ', days: '0', assignee: nil)

        assert_equal [:subject, :feature, :days, :assignee], result.fields.keys
        assert_equal result.fields.values, result.errors
      end
    end
  end

  def test_a_locked_iteration_takes_no_task
    with_backlog_board do |board|
      feature = board.feature
      board.version(1).update!(status: 'locked')
      locked = board.pi.iterations.first

      assert_no_difference 'Issue.count' do
        assert_equal [I18n.t(:text_pi_board_iteration_locked)], create(board, feature, iteration: locked).errors
      end
    end
  end
end
