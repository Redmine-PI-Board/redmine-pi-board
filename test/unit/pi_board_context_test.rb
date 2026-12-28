# frozen_string_literal: true

require_relative '../test_helper'

class PiBoardContextTest < ActiveSupport::TestCase
  def setup
    @project = Project.find(1)            # fixture "eCookbook"
  end

  # A fresh project each time: Project caches its shared versions.
  def context(values = {})
    PiBoardContext.new(Project.find(@project.id), settings: PiBoardSettings.new(values))
  end

  def version(name, due, project: @project, **attrs)
    Version.create!(project: project, name: name, effective_date: due, **attrs)
  end

  def test_versions_are_grouped_by_pi_and_ordered_by_iteration
    version '2026-PI4-I2', '2026-11-01'
    version '2026-PI4-I1', '2026-10-18'
    version '2026-PI4-I10', '2027-01-10'
    version '2026-PI3-I1', '2026-08-02'
    version '2026-PI5-I1', nil
    version 'Release 1.0', '2026-12-24'

    pis = context.pis

    assert_equal %w[2026-PI3 2026-PI4 2026-PI5], pis.map(&:name)
    pis = pis.first(2)
    assert_equal [1, 2, 10], pis.last.iterations.map(&:number)
    assert_equal %w[2026-PI4-I1 2026-PI4-I2 2026-PI4-I10], pis.last.iterations.map(&:name)
  end

  def test_shared_versions_count_but_unshared_ones_of_other_projects_do_not
    version '2026-PI4-I1', '2026-10-18', project: Project.find(2), sharing: 'system'
    version '2026-PI4-I2', '2026-11-01', project: Project.find(2), sharing: 'none'

    assert_equal ['2026-PI4-I1'], context.pi('2026-PI4').iterations.map(&:name)
  end

  def test_duplicate_iteration_names_count_once
    shared = version '2026-PI4-I1', '2026-10-11', project: Project.find(2), sharing: 'system'
    own = version '2026-PI4-I1', '2026-10-18'

    iterations = context.pi('2026-PI4').iterations
    assert_equal [own], iterations.map(&:record), 'the project\'s own version wins'

    own.destroy
    assert_equal [shared], context.pi('2026-PI4').iterations.map(&:record)
  end

  def test_iteration_dates_follow_the_previous_iteration
    version '2026-PI4-I1', '2026-10-18'
    version '2026-PI4-I2', '2026-11-08'   # three weeks
    version '2026-PI4-I3', '2026-11-22'   # two weeks

    iterations = context('pi_start_dates' => { '2026-PI4' => '2026-10-05' }).pi('2026-PI4').iterations

    assert_equal [Date.new(2026, 10, 5), Date.new(2026, 10, 19), Date.new(2026, 11, 9)], iterations.map(&:start_date)
    assert_equal [Date.new(2026, 10, 18), Date.new(2026, 11, 8), Date.new(2026, 11, 22)], iterations.map(&:end_date)
  end

  def test_first_iteration_without_pi_start_date_has_no_start
    version '2026-PI4-I1', '2026-10-18'
    assert_nil context.pi('2026-PI4').iterations.first.start_date
  end

  def test_start_date_field_wins
    field = VersionCustomField.create!(name: 'Start', field_format: 'date')
    first = version '2026-PI4-I1', '2026-10-18'
    first.custom_field_values = { field.id => '2026-10-01' }
    first.save!
    version '2026-PI4-I2', '2026-11-01'

    iterations = context('iteration_start_field_id' => field.id.to_s,
                         'pi_start_dates' => { '2026-PI4' => '2026-10-05' }).pi('2026-PI4').iterations

    assert_equal [Date.new(2026, 10, 1), Date.new(2026, 10, 19)], iterations.map(&:start_date)
    assert_equal Date.new(2026, 10, 1), context('iteration_start_field_id' => field.id.to_s).pi('2026-PI4').start_date
  end

  # The start dates are read for all versions at once: the board reads its PIs on every request.
  def test_start_dates_are_read_without_a_query_per_version
    field = VersionCustomField.create!(name: 'Start', field_format: 'date')
    queries = lambda do
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { context('iteration_start_field_id' => field.id.to_s).pis }
      count
    end
    version '2026-PI4-I1', '2026-10-18'
    User.current # Redmine looks up the anonymous user once
    one_version = queries.call
    version '2026-PI4-I2', '2026-11-01'
    version '2026-PI4-I3', '2026-11-15'

    assert_equal one_version, queries.call
  end

  # Redmine validates the date when a version is saved, so such a value can only come from
  # outside its forms (a database import); it is written directly here for that reason.
  def test_a_start_date_that_is_no_date_counts_as_none
    field = VersionCustomField.create!(name: 'Start', field_format: 'date')
    first = version '2026-PI4-I1', '2026-10-18'
    first.custom_field_values = { field.id => '2026-10-01' }
    first.save!
    first.custom_values.find_by!(custom_field: field).update_column(:value, '01.10.2026')

    pi = context('iteration_start_field_id' => field.id.to_s, 'pi_start_dates' => { '2026-PI4' => '2026-10-05' }).pi('2026-PI4')

    assert_equal Date.new(2026, 10, 5), pi.iterations.first.start_date
  end

  def test_locked_and_closed_iterations
    version '2026-PI4-I1', '2026-10-18', status: 'closed'
    version '2026-PI4-I2', '2026-11-01', status: 'locked'
    version '2026-PI4-I3', '2026-11-15'

    assert_equal [true, true, false], context.pi('2026-PI4').iterations.map(&:locked?)
  end

  def test_custom_pattern_and_any_number_of_iterations
    (1..6).each { |n| version "PI 7 / #{n}", Date.new(2027, 1, 1) + (n * 14) }

    pi = context('iteration_pattern' => '\A(?<pi>PI \d+) / (?<iteration>\d+)\z').pi('PI 7')

    assert_equal (1..6).to_a, pi.iterations.map(&:number)
  end

  def test_iteration_after_another_one_also_across_pis
    version '2026-PI4-I1', '2026-10-18'
    version '2026-PI4-I2', '2026-11-01'
    version '2026-PI5-I1', '2027-01-10'
    ctx = context
    first, second = ctx.pi('2026-PI4').iterations
    last = ctx.pi('2026-PI5').iterations.first

    assert_equal second, ctx.iteration_after(first)
    assert_equal last, ctx.iteration_after(second)
    assert_nil ctx.iteration_after(last)
    assert_nil ctx.iteration_after(nil)
  end

  def test_the_iteration_that_ended_last
    version '2026-PI4-I1', '2026-10-18'
    version '2026-PI4-I2', '2026-11-01'
    board = context

    assert_equal '2026-PI4-I1', board.last_ended_iteration(Date.new(2026, 10, 30)).name
    assert_equal '2026-PI4-I1', board.last_ended_iteration(Date.new(2026, 11, 1)).name, 'the last day still counts'
    assert_equal '2026-PI4-I2', board.last_ended_iteration(Date.new(2026, 11, 2)).name
    assert_nil board.last_ended_iteration(Date.new(2026, 10, 18))
  end

  def test_the_pi_before_another_one
    version '2026-PI4-I1', '2026-10-18'
    version '2026-PI5-I1', '2027-01-10'
    board = context

    assert_equal '2026-PI4', board.pi_before(board.pi('2026-PI5')).name
    assert_nil board.pi_before(board.pi('2026-PI4'))
  end

  def test_no_pis_with_an_invalid_pattern
    version '2026-PI4-I1', '2026-10-18'
    assert_empty context('iteration_pattern' => '(?<pi>').pis
  end

  def test_trackers
    ctx = context('tracker_roles' => { '1' => 'task', '3' => 'task', '2' => 'feature' })

    assert_equal [2], ctx.feature_trackers.map(&:id)
    assert_equal [1, 3], ctx.task_trackers.map(&:id).sort
  end
end

class PiBoardContextTeamsTest < ActiveSupport::TestCase
  def setup
    @project = Project.find(1)            # children: 3, 4, 5 (5 has the child 6)
    @field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                      is_for_all: true, trackers: Tracker.all)
  end

  def context(values)
    PiBoardContext.new(@project, settings: PiBoardSettings.new(values))
  end

  def field_context
    context('team_field_id' => @field.id.to_s)
  end

  def subproject_context
    context('team_source' => 'subprojects')
  end

  def test_custom_field_values_are_teams
    assert_equal %w[Blue Red], field_context.teams.map(&:name)
    assert_equal %w[Blue Red], field_context.teams.map(&:field_value)
  end

  def test_active_direct_subprojects_are_teams
    Project.find(4).update_column(:status, Project::STATUS_ARCHIVED)

    teams = subproject_context.teams

    assert_equal [3, 5], teams.map { |team| team.project.id }.sort
    assert_equal teams.map(&:name).sort_by(&:downcase), teams.map(&:name)
  end

  def test_a_closed_subproject_is_no_team
    Project.find(3).update_column(:status, Project::STATUS_CLOSED)
    assert_equal [4, 5], subproject_context.teams.map { |team| team.project.id }.sort
  end

  def test_the_number_of_teams_is_not_limited
    names = Array.new(40) { |i| format('Team %02d', i + 1) }
    @field.update!(possible_values: names)

    assert_equal names, field_context.teams.map(&:name)
  end

  def test_no_teams_without_a_team_field
    assert_empty context({}).teams
  end

  def test_team_for_issue_by_custom_field
    issue = Issue.find(1)
    issue.custom_field_values = { @field.id => 'Red' }
    issue.save!

    assert_equal 'Red', field_context.team_for(issue).name
    assert_nil field_context.team_for(Issue.find(2)), 'empty field: no team'
  end

  def test_team_for_issue_by_subproject
    ctx = subproject_context

    assert_equal 3, ctx.team_for(Issue.new(project: Project.find(3))).project.id
    assert_equal 5, ctx.team_for(Issue.new(project: Project.find(6))).project.id, 'grandchild belongs to its team'
    assert_nil ctx.team_for(Issue.new(project: @project)), 'parent project: no team'
  end

  def test_team_field_must_be_enabled_in_the_whole_tree
    @field.update!(is_for_all: false, projects: Project.where(id: [1, 3, 4]))
    assert_includes field_context.configuration_errors, :text_pi_board_team_field_projects

    @field.update!(projects: Project.where(id: [1, 3, 4, 5, 6]))
    assert_not_includes field_context.configuration_errors, :text_pi_board_team_field_projects

    @field.update!(is_for_all: true, projects: [])
    assert_not_includes field_context.configuration_errors, :text_pi_board_team_field_projects
  end

  def test_team_field_may_miss_closed_and_archived_projects
    Project.find(6).update_column(:status, Project::STATUS_CLOSED)
    @field.update!(is_for_all: false, projects: Project.where(id: [1, 3, 4, 5]))
    assert_not_includes field_context.configuration_errors, :text_pi_board_team_field_projects
  end

  def test_configuration_errors_include_the_settings_errors
    assert_includes context({}).configuration_errors, :text_pi_board_team_field_missing
  end

  def test_team_attributes_by_custom_field
    ctx = field_context
    red = ctx.teams.find { |team| team.name == 'Red' }
    issue = Issue.find(1)

    assert_equal({ 'custom_field_values' => { @field.id.to_s => 'Red' } }, ctx.team_attributes(issue, red))
    set_team(issue, 'Red')
    assert_equal({ 'custom_field_values' => { @field.id.to_s => '' } }, ctx.team_attributes(issue, nil))
    assert_empty ctx.team_attributes(issue, red), 'already in the row'
  end

  def test_team_attributes_by_subproject
    ctx = subproject_context
    team3 = ctx.teams.find { |t| t.project.id == 3 }
    team5 = ctx.teams.find { |t| t.project.id == 5 }

    assert_equal({ 'project_id' => '3' }, ctx.team_attributes(Issue.find(1), team3))
    assert_equal({ 'project_id' => '1' }, ctx.team_attributes(Issue.new(project: Project.find(3)), nil))
    assert_empty ctx.team_attributes(Issue.new(project: Project.find(6)), team5),
                 'an issue in a grandchild project stays where it is'
    assert_empty ctx.team_attributes(Issue.new(project: @project), nil)
  end

  def test_team_attributes_move_an_issue_through_redmine
    issue = Issue.find(1)
    issue.send(:safe_attributes=, field_context.team_attributes(issue, field_context.teams.first), User.find(2))
    issue.save!

    assert_equal 'Blue', issue.reload.custom_field_value(@field)
  end

  # The project in which a task of a team row is created: the subproject, or the
  # board's project for "No team"; with a team field the row has none.
  def test_row_project_of_a_team
    ctx = subproject_context
    team3 = ctx.teams.find { |t| t.project.id == 3 }

    assert_equal Project.find(3), ctx.row_project(team3)
    assert_equal @project, ctx.row_project(nil)
    assert_nil field_context.row_project(field_context.teams.first)
    assert_nil field_context.row_project(nil)
  end

  def test_iterations_in_versions_unless_in_custom_fields
    assert context({}).iterations_in_versions?
    assert_not context('iteration_source' => 'custom_field').iterations_in_versions?
  end

  def test_no_team_attributes_without_a_team_field
    assert_nil context({}).team_attributes(Issue.find(1), nil)
  end

  def test_no_team_change_errors_for_custom_field_teams
    assert_empty field_context.team_change_errors(Issue.find(1), field_context.teams.first, User.find(1))
  end

  def test_team_change_errors_for_subproject_moves
    ctx = subproject_context
    team3 = ctx.teams.find { |t| t.project.id == 3 }
    feature = Issue.find(2)                              # in project 1
    version = Version.create!(project: @project, name: '2026-PI4-I1', sharing: 'none')
    issue = Issue.find(1)
    issue.update!(fixed_version: version, parent_issue_id: feature.id)
    Project.find(3).update!(trackers: Tracker.where.not(id: issue.tracker_id))

    with_settings cross_project_subtasks: '' do
      assert_equal [:text_pi_board_move_tracker, :text_pi_board_move_version, :text_pi_board_move_parent],
                   ctx.team_change_errors(issue, team3, User.find(1))
    end

    Project.find(3).update!(trackers: Tracker.all)
    version.update!(sharing: 'tree')
    with_settings cross_project_subtasks: 'tree' do
      assert_empty ctx.team_change_errors(issue, team3, User.find(1))

      User.current = User.find(1)          # Redmine checks moves for the current user
      issue.send(:safe_attributes=, ctx.team_attributes(issue, team3), User.current)
      issue.save!
    ensure
      User.current = nil
    end
    issue.reload
    assert_equal [3, version, feature], [issue.project_id, issue.fixed_version, issue.parent]
  end

  def test_team_change_errors_without_permission_in_the_target
    ctx = subproject_context
    team3 = ctx.teams.find { |t| t.project.id == 3 }

    assert_includes ctx.team_change_errors(Issue.find(1), team3, User.anonymous), :text_pi_board_move_not_allowed
  end

  def test_no_team_change_errors_when_staying_in_the_row
    ctx = subproject_context
    team5 = ctx.teams.find { |t| t.project.id == 5 }
    assert_empty ctx.team_change_errors(Issue.new(project: Project.find(6)), team5, User.anonymous)
  end

  private

  def set_team(issue, value)
    issue.custom_field_values = { @field.id => value }
    issue.save!
  end
end

class PiBoardContextFieldsTest < ActiveSupport::TestCase
  def setup
    @pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true, trackers: Tracker.all)
    @remaining_field = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true,
                                                trackers: Tracker.all)
    @context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(
      'pi_field_id' => @pi_field.id.to_s, 'remaining_estimate_field_id' => @remaining_field.id.to_s
    ))
    @issue = Issue.find(1)
  end

  def set_fields(values)
    @issue.custom_field_values = values
    @issue.estimated_hours = 16
    @issue.save!
    @issue.reload
  end

  def test_pi_of_feature
    set_fields(@pi_field.id => '2026-PI4')
    assert_equal '2026-PI4', @context.pi_of(@issue)
    assert_nil @context.pi_of(Issue.find(2))
  end

  def test_pi_attributes_plan_a_feature_through_redmine
    @issue.send(:safe_attributes=, @context.pi_attributes('2026-PI5'), User.find(2))
    @issue.save!
    assert_equal '2026-PI5', @context.pi_of(@issue.reload)
  end

  def test_estimates_are_in_days
    set_fields(@remaining_field.id => '6')
    assert_equal 2.0, @context.estimate_of(@issue)
    assert_equal 0.75, @context.remaining_estimate_of(@issue)
    assert_nil @context.remaining_estimate_of(Issue.find(2))
    assert_nil @context.estimate_of(Issue.new)
  end

  # Redmine validates the number when the issue is saved, so the value is written directly, as
  # an import past Redmine would leave it.
  def test_a_remaining_estimate_that_is_no_number_counts_as_none
    set_fields(@remaining_field.id => '6')
    @issue.custom_values.find_by!(custom_field: @remaining_field).update_column(:value, 'six')

    assert_nil @context.remaining_estimate_of(@issue.reload)
  end

  def test_hours_per_day_converts_estimates
    set_fields(@remaining_field.id => '6')
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(
      'remaining_estimate_field_id' => @remaining_field.id.to_s, 'hours_per_day' => '1'
    ))
    assert_equal 16.0, context.estimate_of(@issue), 'the teams type days into the estimated time'
    assert_equal 6.0, context.remaining_estimate_of(@issue)
  end

  # Also when the hours of a day are no whole number, or less than one.
  def test_an_estimate_of_two_decimals_comes_back_as_it_was_set
    estimates = [0.9, 0.33, 0.01, 12.34]
    %w[8 8.4 7.7 1 0.5].each do |hours|
      context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new('hours_per_day' => hours))
      estimates.each do |days|
        @issue.update!(context.estimate_attributes(days))

        assert_equal days, context.estimate_of(@issue.reload).round(2), "#{hours} hours per day"
      end
    end
  end

  def test_estimate_attributes_set_days_through_redmine
    @issue.send(:safe_attributes=, @context.estimate_attributes(1.5), User.find(2))
    @issue.save!
    assert_equal 12.0, @issue.reload.estimated_hours
    assert_equal 1.5, @context.estimate_of(@issue)
    assert_equal({ 'estimated_hours' => nil }, @context.estimate_attributes(nil))
  end

  def test_remaining_estimate_attributes_set_days_in_hours_through_redmine
    @issue.send(:safe_attributes=, @context.remaining_estimate_attributes(0.75), User.find(2))
    @issue.save!
    assert_equal '6.0', @issue.reload.custom_field_value(@remaining_field)
    assert_equal({ 'custom_field_values' => { @remaining_field.id.to_s => '' } }, @context.remaining_estimate_attributes(nil),
                 'nil clears it')
  end

  def test_no_remaining_estimate_attributes_without_its_field
    builtin = PiBoardSettings.new('remaining_estimate_field_id' => PiBoardSettings::BUILTIN_REMAINING_ESTIMATE)
    [PiBoardSettings.new({}), builtin].each do |settings|
      assert_equal({}, PiBoardContext.new(Project.find(1), settings: settings).remaining_estimate_attributes(1))
    end
  end

  def test_feature_estimate_is_read_in_days_from_its_field
    field = IssueCustomField.create!(name: 'Feature days', field_format: 'float', is_for_all: true, trackers: Tracker.all)
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new('feature_estimate_field_id' => field.id.to_s))

    set_fields(field.id => '12.5')
    assert_equal 12.5, context.feature_estimate_of(@issue), 'days, not converted with the hours per day'
    assert_nil context.feature_estimate_of(Issue.find(2)), 'no value'
    assert_equal 2.0, @context.feature_estimate_of(@issue), 'without the field: the estimated time in days'

    field.update!(is_for_all: false, projects: [Project.find(1)])
    assert_includes PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new('feature_estimate_field_id' => field.id.to_s))
                                  .configuration_errors, :text_pi_board_feature_estimate_field_projects
  end

  def test_task_may_overlap_when_its_overlap_field_is_set
    field = IssueCustomField.create!(name: 'May overlap', field_format: 'bool', is_for_all: true, trackers: Tracker.all)
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new('overlap_field_id' => field.id.to_s))

    set_fields(field.id => '1')
    assert context.may_overlap?(@issue)
    assert_not @context.may_overlap?(@issue), 'no overlap field, no overlap'
    set_fields(field.id => '0')
    assert_not context.may_overlap?(@issue)
    assert_not context.may_overlap?(Issue.find(2)), 'not set'

    field.update!(is_for_all: false, projects: [Project.find(1)])
    assert_includes PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new('overlap_field_id' => field.id.to_s))
                                  .configuration_errors, :text_pi_board_overlap_field_projects
  end

  def test_no_pi_attributes_without_pi_field
    assert_nil PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(nil)).pi_attributes('2026-PI4')
  end

  def test_no_remaining_estimate_without_field
    set_fields(@remaining_field.id => '6.5')
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(nil))
    assert_nil context.remaining_estimate_of(@issue)
    assert_nil context.pi_of(@issue)
  end

  # Redmine's estimated remaining time is the estimated time less the % done.
  def test_remaining_estimate_from_redmines_estimated_remaining_time
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(
      'remaining_estimate_field_id' => PiBoardSettings::BUILTIN_REMAINING_ESTIMATE
    ))
    set_fields({})
    @issue.update!(done_ratio: 75)

    assert context.remaining_estimate?
    assert_not context.remaining_estimate_editable?, 'Redmine computes it'
    assert_equal 0.5, context.remaining_estimate_of(@issue), '16 h less 75 %, in days'
    assert_equal 0.5, context.load_of(@issue)
    @issue.update!(estimated_hours: nil)
    assert_nil context.remaining_estimate_of(@issue), 'no estimate, no remaining estimate (Redmine says 0)'
  end

  # Where Redmine sets the % done by status, the remaining time follows the status.
  def test_redmines_estimated_remaining_time_follows_the_status
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(
      'remaining_estimate_field_id' => PiBoardSettings::BUILTIN_REMAINING_ESTIMATE
    ))
    set_fields({})
    status = IssueStatus.find(2)
    status.update!(default_done_ratio: 50)
    with_settings(issue_done_ratio: 'issue_status') do
      @issue.update!(status: status)
      assert_equal 1.0, context.remaining_estimate_of(@issue.reload)
    end
  end

  def test_remaining_estimate_in_a_custom_field_may_be_changed_on_the_board
    assert @context.remaining_estimate?
    assert @context.remaining_estimate_editable?
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(nil))
    assert_not context.remaining_estimate?
    assert_not context.remaining_estimate_editable?
  end

  def test_mapped_fields_must_be_enabled_in_the_whole_tree
    @pi_field.update!(is_for_all: false, projects: [Project.find(1)])
    @remaining_field.update!(is_for_all: false, projects: [Project.find(1)])

    errors = @context.configuration_errors
    assert_includes errors, :text_pi_board_pi_field_projects
    assert_includes errors, :text_pi_board_remaining_estimate_field_projects

    @pi_field.update!(is_for_all: true)
    @remaining_field.update!(is_for_all: true)
    errors = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(
      'pi_field_id' => @pi_field.id.to_s, 'remaining_estimate_field_id' => @remaining_field.id.to_s
    )).configuration_errors
    assert_not_includes errors, :text_pi_board_pi_field_projects
    assert_not_includes errors, :text_pi_board_remaining_estimate_field_projects
  end
end

# A setup with the PI in a year field and a number field, and the
# iteration of a task in a third field. Versions are only the calendar.
class PiBoardContextIterationFieldsTest < ActiveSupport::TestCase
  def setup
    @year = IssueCustomField.create!(name: 'PI Year', field_format: 'list', possible_values: %w[2026 2027],
                                     is_for_all: true, trackers: Tracker.all)
    @pi_field = IssueCustomField.create!(name: 'PI', field_format: 'list', possible_values: %w[4 5],
                                         is_for_all: true, trackers: Tracker.all)
    @iteration = IssueCustomField.create!(name: 'PI Iteration', field_format: 'list', possible_values: %w[1 2],
                                          is_for_all: true, trackers: Tracker.all)
    @i1 = Version.create!(project_id: 1, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project_id: 1, name: '2026-PI4-I2', effective_date: '2026-11-01')
    @context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(
      'pi_field_id' => @pi_field.id.to_s, 'pi_year_field_id' => @year.id.to_s,
      'iteration_source' => 'custom_field', 'iteration_field_id' => @iteration.id.to_s
    ))
    @issue = Issue.find(1)
  end

  def apply(attributes)
    @issue.send(:safe_attributes=, attributes, User.find(2))
    @issue.save!
    @issue.reload
  end

  def test_pi_is_named_after_year_and_number
    apply('custom_field_values' => { @year.id.to_s => '2026', @pi_field.id.to_s => '4' })
    assert_equal '2026-PI4', @context.pi_of(@issue)
    apply('custom_field_values' => { @year.id.to_s => '' })
    assert_nil @context.pi_of(@issue)
  end

  def test_pi_attributes_write_year_and_number
    apply(@context.pi_attributes('2027-PI5'))
    assert_equal '2027-PI5', @context.pi_of(@issue)
  end

  def test_iteration_of_a_task_comes_from_its_fields
    apply(@context.iteration_attributes(@context.pi('2026-PI4').iterations.last))
    assert_equal @i2, @context.iteration_of(@issue).record
    assert_equal '2', @issue.custom_field_value(@iteration)
    assert_nil @issue.fixed_version

    apply(@context.iteration_attributes(nil))
    assert_nil @context.iteration_of(@issue)
    assert_equal '2026-PI4', @context.pi_of(@issue), 'unplanned keeps the PI'
  end

  def test_versions_as_iterations_use_the_target_version
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(nil))
    apply(context.iteration_attributes(context.pi('2026-PI4').iterations.first))
    assert_equal @i1, @issue.fixed_version
    assert_equal @i1, context.iteration_of(@issue).record
  end
end

# The people of the board and their teams.
class PiBoardContextPeopleTest < ActiveSupport::TestCase
  # Active members of project 1 and its subprojects: Dave Lopper (3) and John
  # Smith (2) in project 1, Redmine Admin (1) and User Misc (8) in the private
  # subproject 5. User 5 is a locked member, user 4 is no member.
  def setup
    @project = Project.find(1)
    @team_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                           is_for_all: true, trackers: Tracker.all)
    @person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue Green])
    { 2 => 'Red', 3 => 'Red', 8 => 'Blue', 1 => 'Green', 5 => 'Red', 4 => 'Blue' }.each do |id, team|
      user = User.find(id)
      user.custom_field_values = { @person_field.id => team }
      user.save!
    end
  end

  def context(values = { 'person_team_field_id' => @person_field.id.to_s })
    PiBoardContext.new(@project, settings: PiBoardSettings.new({ 'team_field_id' => @team_field.id.to_s }.merge(values)))
  end

  def team(name, ctx = context)
    ctx.teams.find { |team| team.name == name }
  end

  def test_person_lanes_need_the_setting
    assert context.person_lanes?
    assert_not context({}).person_lanes?
  end

  def test_members_of_a_team_are_its_active_members_sorted_by_name
    assert_equal [3, 2], context.members(team('Red')).map(&:id)
    assert_equal [8], context.members(team('Blue')).map(&:id), 'members of subprojects count'
  end

  def test_members_without_a_team_or_with_an_unknown_one_have_no_team
    User.find(3).update!(custom_field_values: { @person_field.id => '' })

    assert_equal [3, 1], context.members(nil).map(&:id)
    assert_equal [2], context.members(team('Red')).map(&:id)
  end

  def test_team_of_a_user
    ctx = context
    assert_equal team('Red', ctx), ctx.team_of(User.find(2))
    assert_equal team('Blue', ctx), ctx.team_of(User.find(8))
    assert_nil ctx.team_of(User.find(1)), 'Green is no team'
    assert_nil ctx.team_of(User.find(7)), 'no value'
  end

  def test_teams_are_matched_by_name_with_subprojects_as_teams
    @person_field.update!(possible_values: ['Private child of eCookbook', 'Red'])
    User.find(8).update!(custom_field_values: { @person_field.id => 'Private child of eCookbook' })
    ctx = context('team_source' => 'subprojects', 'person_team_field_id' => @person_field.id.to_s)

    assert_equal Project.find(5), ctx.team_of(User.find(8)).project
    assert_equal [8], ctx.members(ctx.team_of(User.find(8))).map(&:id)
  end

  def test_without_the_setting_every_member_has_no_team
    ctx = context({})

    assert_equal [3, 2, 1, 8], ctx.members(nil).map(&:id)
    assert_empty ctx.members(team('Red', ctx))
    assert_nil ctx.team_of(User.find(2))
  end

  def test_only_people_the_user_may_see
    Role.find(2).update!(users_visibility: 'members_of_visible_projects')

    with_current_user User.find(3) do      # developer in project 1, no member of the private subproject 5
      assert_equal [3, 2], context.members(team('Red')).map(&:id)
      assert_empty context.members(team('Blue'))
      assert_empty context.members(nil)
    end
  end
end
