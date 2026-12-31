# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_people_support'

# Redmine can show a custom field to some roles only. Whoever may not see a field of the board gets the board as if the
# field were empty, and is told when something cannot be saved because of it.
class PiBoardHiddenFieldsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport
  include PiBoardPeopleSupport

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

  # On the PI summary a task whose iteration is hidden counts as not planned, and the feature says so instead of its place.
  def test_the_summary_does_not_give_away_a_hidden_iteration
    with_hidden do |board, sees, does_not|
      number = IssueCustomField.create!(name: 'Iteration', field_format: 'int', is_for_all: true, tracker_ids: [1, 2], visible: false,
                                        roles: sees.roles_for_project(board.project))
      task = board.task(parent: board.feature)
      task.update!(custom_field_values: { number.id.to_s => '2', board.settings['pi_field_id'] => PiBoardBacklogBoard::PI })
      told = lambda do
        entry = PiBoardSummary.new(board.context, board.pi, board.scope).rows.flat_map { |row| row.features.values.flatten }.sole
        [entry.iteration_id, entry.last_iteration&.name, entry.unplanned]
      end

      with_board_settings(board, { 'iteration_source' => 'custom_field', 'iteration_field_id' => number.id.to_s }) do
        assert_equal [board.version(2).id, '2026-PI4-I2', 0], as(sees, &told)
        assert_equal [nil, nil, 1], as(does_not, &told)
      end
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
        PiBoardTaskCreator.new(board.context).create_in_cell(
          board.feature, subject: 'Login', days: '2', assignee: sees, iteration: board.iteration(1),
                         team: board.context.teams.find { |candidate| candidate.name == team }
        )
      end
      as(does_not) do
        assert_no_difference(-> { Issue.where(subject: 'Login').count }) do
          assert_equal [I18n.t(:text_pi_board_task_forbidden)], create.call('Alpha').errors
        end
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

  # The same board, whose versions have a field that only the first of the two sees, with these settings.
  def with_hidden_version_field(setting, format, extra = {})
    with_hidden do |board, sees, does_not|
      field = VersionCustomField.create!(name: 'Of versions', visible: false, roles: sees.roles_for_project(board.project), **format)
      with_board_settings(board, { setting => field.id.to_s }.merge(extra)) { yield board, field, sees, does_not }
    end
  end

  def with_hidden_start(&) = with_hidden_version_field('iteration_start_field_id', { field_format: 'date' }, &)

  def with_hidden_release_type(&)
    with_hidden_version_field('release_type_field_id', { field_format: 'list', possible_values: %w[Release] }, { 'release_types' => %w[Release] }, &)
  end

  # Another project that shares its versions with the board. Nobody has a role there.
  def shared_version(name, date, values)
    Version.create!(project: Project.generate!, name: name, effective_date: date, sharing: 'system', custom_field_values: values)
  end

  def test_who_may_not_see_the_start_dates_gets_the_iterations_as_without_them
    with_hidden_start do |board, field, sees, does_not|
      { 1 => '2026-11-04', 2 => '2026-11-17' }.each { |number, day| board.version(number).reload.update!(custom_field_values: { field.id.to_s => day }) }
      starts = -> { board.pi.iterations.map { |iteration| iteration.start_date.iso8601 } }

      assert_equal %w[2026-11-04 2026-11-17], as(sees, &starts)
      assert_equal %w[2026-11-02 2026-11-14], as(does_not, &starts), 'the start of the PI, and the day after the first iteration'
    end
  end

  def test_who_may_not_see_the_release_type_gets_no_milestones
    with_hidden_release_type do |board, field, sees, does_not|
      board.version(1).reload.update!(custom_field_values: { field.id.to_s => 'Release' })
      releases = lambda do
        [PiBoardMilestones.new(board.context, board.pi).all, PiBoardSummary.new(board.context, board.pi, board.scope).markers(board.iteration(1))].map(&:size)
      end

      assert_equal [1, 1], as(sees, &releases)
      assert_equal [0, 0], as(does_not, &releases)
    end
  end

  # As on Redmine's own page of such a version: the roles in its project count, not those in the board's.
  def test_a_shared_version_shows_its_fields_to_the_roles_of_its_own_project
    with_hidden_start do |board, field, sees, _|
      other = shared_version('2026-PI4-I3', '2026-12-11', { field.id.to_s => '2026-12-01' }).project
      start = -> { board.iteration(3).start_date.iso8601 }
      assert_equal '2026-11-28', as(sees, &start)

      User.add_to_project(sees, other, field.roles.sole)
      assert_equal '2026-12-01', as(sees, &start)
    end
  end

  def test_a_shared_release_is_one_for_the_roles_of_its_own_project
    with_hidden_release_type do |board, field, sees, _|
      other = shared_version('1.0', '2026-11-10', { field.id.to_s => 'Release' }).project
      names = -> { PiBoardMilestones.new(board.context, board.pi).all.map(&:name) }
      assert_empty as(sees, &names)

      User.add_to_project(sees, other, field.roles.sole)
      assert_equal ['1.0'], as(sees, &names)
    end
  end

  # Redmine shows a hidden field of people to administrators only.
  def test_who_may_not_see_the_teams_of_people_gets_no_lanes_for_them
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |person|
        board.task(iteration: 1, team: 'Beta', assignee: person)
        shown = lambda do
          view = PiBoardView.new(board.project, { pi: PiBoardBacklogBoard::PI, lanes: 'people' })
          [view.lanes, view.context.team_of(person)&.name, view.context.members(nil).map(&:id)]
        end
        assert_equal ['people', 'Alpha', []], as(person, &shown)

        UserCustomField.find_by!(name: 'Team').update!(visible: false)
        assert_equal ['teams', nil, [person.id]], as(person, &shown)
        assert_equal ['people', 'Alpha', []], shown.call, 'an administrator sees every field'
      end
    end
  end

  # The settings and the board keep them.
  def test_a_hidden_field_of_versions_or_people_stays_configured
    with_hidden_start do |board, field, _, does_not|
      as(does_not) do
        assert_equal field, board.context.settings.iteration_start_field
        assert_equal({ iteration_start_field: field }, board.context.settings.hidden_fields)
        assert_empty board.context.configuration_errors
      end
      with_board_settings(board, 'iteration_start_field_id' => field.id.to_s, 'iteration_calendar' => 'plugin') do
        assert_empty board.context.settings.hidden_fields, 'the calendar of the plugin has its own start dates'
      end
    end
  end
end
