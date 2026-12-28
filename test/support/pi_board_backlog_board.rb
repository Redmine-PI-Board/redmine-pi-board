# frozen_string_literal: true

require_relative '../test_helper'

# A fully configured board for the PI backlog tests: a PI with two iterations, a task
# and a feature tracker, the Team, PI and (optional) Rank fields, and helpers to
# create features and tasks. Use it through with_backlog_board.
class PiBoardBacklogBoard
  PI = '2026-PI4'
  OTHER_PI = '2026-PI5'
  attr_reader :project, :team_field

  def initialize(rank: true)
    @task_tracker = Tracker.find(1)
    @feature_tracker = Tracker.find(2)
    @project = Project.generate!
    @project.trackers = [@task_tracker, @feature_tracker]
    @project.enable_module!(:program_board)
    tracker_ids = [@task_tracker.id, @feature_tracker.id]
    field = lambda do |name, format, extra = {}|
      IssueCustomField.create!({ name: name, field_format: format, is_for_all: true, tracker_ids: tracker_ids }.merge(extra))
    end
    @team_field = field.call('Team', 'list', possible_values: %w[Alpha Beta])
    @pi_field = field.call('PI', 'string')
    @rank_field = field.call('Rank', 'float') if rank
    @versions = { 1 => Version.create!(project: @project, name: "#{PI}-I1", status: 'open', effective_date: Date.new(2026, 11, 13)),
                  2 => Version.create!(project: @project, name: "#{PI}-I2", status: 'open', effective_date: Date.new(2026, 11, 27)) }
  end

  def settings
    { 'tracker_roles' => { @task_tracker.id.to_s => 'task', @feature_tracker.id.to_s => 'feature' },
      'team_source' => 'custom_field', 'team_field_id' => @team_field.id.to_s,
      'pi_field_id' => @pi_field.id.to_s, 'rank_field_id' => (@rank_field ? @rank_field.id.to_s : ''),
      'iteration_source' => 'versions', 'refresh_interval' => '0', 'dependency_relation_type' => 'precedes',
      'pi_start_dates' => { '0' => { 'pi' => PI, 'date' => '2026-11-02' } } }
  end

  def context = PiBoardContext.new(@project)
  def pi = context.pi(PI)
  def scope(user = User.current) = PiBoardScope.new(@project, user)
  def grid = PiBoardGrid.new(context, pi, scope)
  def version(number) = @versions[number]
  def iteration(number) = pi.iterations.find { |i| i.number == number }

  # The cards of the "No team" row in iteration 1 or 2 (nil: Unplanned), in order.
  def cards(number = nil)
    grid.cards(nil, number && iteration(number))
  end

  def backlog
    grid = self.grid
    PiBoardBacklog.new(PiBoardFeatures.new(context, pi, scope, grid), grid)
  end

  def feature(subject: 'Feature', rank: nil, priority: nil, pi: PI, estimate: nil)
    values = {}
    values[@pi_field.id.to_s] = pi if pi
    values[@rank_field.id.to_s] = rank.to_s if rank && @rank_field
    Issue.generate!({ project: @project, tracker: @feature_tracker, subject: subject, author: User.find(1),
                      priority: priority && IssuePriority.find_by!(name: priority),
                      estimated_hours: estimate, custom_field_values: values }.compact)
  end

  # A task of the board: unplanned, or planned for iteration 1 or 2.
  def task(parent: nil, subject: 'Task', rank: nil, priority: nil, iteration: nil, team: nil, assignee: nil, closed: false,
           estimate: nil)
    values = {}
    values[@team_field.id.to_s] = team if team
    values[@rank_field.id.to_s] = rank.to_s if rank && @rank_field
    issue = Issue.generate!({ project: @project, tracker: @task_tracker, subject: subject, author: User.find(1),
                              parent_issue_id: parent&.id, assigned_to: assignee, estimated_hours: estimate,
                              priority: priority && IssuePriority.find_by!(name: priority),
                              fixed_version_id: iteration && @versions[iteration].id,
                              custom_field_values: values }.compact)
    Issue.where(id: issue.id).update_all(status_id: IssueStatus.where(is_closed: true).first.id) if closed
    issue.reload
  end

  # Changes an issue's team or rank through Redmine, as the issue form does.
  def set_team(issue, team)
    issue.reload.update!(custom_field_values: { @team_field.id.to_s => team })
  end

  def set_rank(issue, rank)
    issue.reload.update!(custom_field_values: { @rank_field.id.to_s => rank&.to_s })
  end

  def set_pi(feature, name)
    feature.reload.update!(custom_field_values: { @pi_field.id.to_s => name })
  end

  def rank(issue)
    value = issue.reload.custom_field_value(@rank_field)
    Float(value) if value.present?
  end

  # A member of the project who may be assigned issues. Each one has a name of its
  # own: Redmine's generator gives every user the same name.
  def member
    @member_count = (@member_count || 0) + 1
    user = User.generate!(firstname: "Member#{@member_count}", lastname: "Test#{@member_count}")
    User.add_to_project(user, @project, Role.find(1))
    user
  end

  # A member of the project with exactly these permissions.
  def user_with(*permissions)
    user = User.generate!
    User.add_to_project(user, @project, Role.generate!(permissions: permissions))
    user
  end
end

module PiBoardBacklogSupport
  def with_backlog_board(rank: true)
    board = PiBoardBacklogBoard.new(rank: rank)
    User.current = User.find(1)
    with_settings(plugin_redmine_pi_board: board.settings) { yield board }
  end

  # The board's settings with these values instead, for the block.
  def with_board_settings(board, values, &)
    with_settings(plugin_redmine_pi_board: board.settings.merge(values), &)
  end
end
