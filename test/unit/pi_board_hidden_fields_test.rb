# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# Redmine can show a custom field to some roles only. Whoever may not see a field of the board gets the board as if the
# field were empty, and is told when something cannot be saved because of it.
class PiBoardHiddenFieldsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  PLANNER = [:view_issues, :add_issues, :edit_issues, :manage_subtasks, :view_program_board, :edit_program_board].freeze

  # The board, somebody whose role sees the fields of these settings and somebody whose role does not.
  def with_hidden(*settings)
    with_backlog_board do |board|
      sees, does_not = Array.new(2) do
        Role.generate!(permissions: PLANNER, assignable: true).tap { |role| role.copy_workflow_rules(Role.find(1)) }
      end
      settings.each { |setting| field(board, setting).update!(visible: false, roles: [sees]) }
      yield board, *[sees, does_not].map { |role| User.generate!.tap { |user| User.add_to_project(user, board.project, role) } }
    end
  end

  def field(board, setting) = IssueCustomField.find(board.settings[setting])

  # What the block gives for this user.
  def as(user)
    User.current = User.find(user.id)
    yield
  ensure
    User.current = User.find(1)
  end

  def test_only_who_sees_a_field_gets_its_value
    with_hidden('team_field_id', 'rank_field_id') do |board, sees, does_not|
      task = board.task(team: 'Alpha', rank: 5)
      read = lambda do
        context = board.context
        [context.team_for(Issue.find(task.id))&.name, context.rank_of(Issue.find(task.id)), context.rankable?]
      end

      assert_equal ['Alpha', 5.0, true], as(sees, &read)
      assert_equal [nil, nil, false], as(does_not, &read)
      assert_equal ['Alpha', 5.0, true], read.call, 'an administrator sees every field'
    end
  end

  # The values are read in one query for many issues.
  def test_values_read_together_are_hidden_too
    with_hidden('team_field_id') do |board, sees, does_not|
      board.task(team: 'Alpha', iteration: 1)
      teams = lambda do
        context = board.context
        Issue.all.to_a.tap { |issues| context.preload_custom_values(issues) }.map { |issue| context.team_for(issue)&.name }
      end

      assert_includes as(sees, &teams), 'Alpha'
      assert_equal [nil], as(does_not, &teams).uniq
    end
  end

  # A role counts in its project only.
  def test_a_field_is_shown_in_the_projects_of_the_role
    with_hidden('pi_field_id') do |board, sees, does_not|
      child = Project.generate_with_parent!(board.project, trackers: board.project.trackers)
      User.add_to_project(sees, child, does_not.roles_for_project(board.project))
      Member.find_by(user_id: sees.id, project_id: child.id).update!(role_ids: does_not.roles_for_project(board.project).map(&:id))
      here = board.feature
      there = board.feature
      there.update_columns(project_id: child.id)

      as(sees) do
        assert_equal ['2026-PI4', nil], [here, there].map { |feature| board.context.pi_of(Issue.find(feature.id)) }
        assert_equal [here.id], PiBoardFeatures.planned_for(board.context, board.pi, board.scope).ids
      end
      assert_empty(as(does_not) { PiBoardFeatures.planned_for(board.context, board.pi, board.scope) })
    end
  end

  # The open tasks can all be cards of the PI, a closed one only if it is planned for it.
  def test_the_search_for_the_tasks_of_a_pi_does_not_tell_a_hidden_pi
    with_hidden('pi_field_id') do |board, sees, does_not|
      iteration_field = IssueCustomField.create!(name: 'Iteration', field_format: 'int', is_for_all: true, tracker_ids: [1])
      with_board_settings(board, 'iteration_source' => 'custom_field', 'iteration_field_id' => iteration_field.id.to_s) do
        task = board.task(closed: true)
        task.update!(custom_field_values: { board.settings['pi_field_id'] => '2026-PI4', iteration_field.id.to_s => '1' })
        candidates = -> { board.grid.candidate_tasks.ids }

        assert_equal [task.id], as(sees, &candidates)
        assert_equal [task.id], as(sees) { board.grid.cards(nil, board.iteration(1)).map(&:id) }
        assert_empty as(does_not, &candidates)
      end
    end
  end

  def test_a_move_that_changes_a_hidden_field_is_refused_and_every_other_is_saved
    with_hidden('team_field_id', 'rank_field_id') do |board, _, does_not|
      task = board.task(team: 'Alpha', iteration: 1, rank: 5)
      move = ->(**to) { PiBoardIssueUpdater.new(board.context).move(Issue.find(task.id), **to) }
      as(does_not) do
        beta = board.context.teams.last

        assert_equal [I18n.t(:text_pi_board_move_forbidden)], move.call(team: beta)
        assert_empty move.call(team: nil, iteration: board.iteration(2)), 'the row "No team", where they see the card'
      end

      assert_equal ['Alpha', 5.0, board.version(2)], [task.reload.custom_field_value(board.team_field), board.rank(task), task.fixed_version]
    end
  end

  def test_a_task_that_would_be_without_its_team_is_not_created
    with_hidden('team_field_id') do |board, sees, does_not|
      create = lambda do |team|
        PiBoardTaskCreator.new(board.context).create_in_cell(board.feature, subject: 'Login', days: '2', assignee: sees, iteration: board.iteration(1),
                                                                            team: board.context.teams.find { |candidate| candidate.name == team })
      end
      as(does_not) do
        assert_no_difference(-> { Issue.where(subject: 'Login').count }) { assert_equal [I18n.t(:text_pi_board_task_forbidden)], create.call('Alpha').errors }
        assert_empty create.call(nil).errors
      end
      assert_equal 'Alpha', as(sees) { create.call('Alpha').issue.reload.custom_field_value(board.team_field) }
    end
  end

  def test_a_feature_is_not_created_without_its_pi
    with_hidden('pi_field_id') do |board, _, does_not|
      errors = as(does_not) { PiBoardFeatureCreator.new(board.context).create(board.project, 'New', nil, nil, '2026-PI4').errors }

      assert_equal [I18n.t(:text_pi_board_feature_forbidden)], errors
    end
  end
end
