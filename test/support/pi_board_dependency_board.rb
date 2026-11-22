# frozen_string_literal: true

require_relative '../test_helper'

# A small, fully configured board for the dependency tests: a PI with one
# iteration, a task and a feature tracker, and tasks on the board. Use it
# through with_dependency_board.
class PiBoardDependencyBoard
  PI = '2026-PI4'
  attr_reader :project

  def initialize(relation_type: 'precedes')
    @relation_type = relation_type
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
    @version = Version.create!(project: @project, name: "#{PI}-I1", status: 'open', effective_date: Date.new(2026, 11, 13))
    @other_version = Version.create!(project: @project, name: '2026-PI5-I1', status: 'open', effective_date: Date.new(2027, 2, 12))
  end

  def settings
    { 'tracker_roles' => { @task_tracker.id.to_s => 'task', @feature_tracker.id.to_s => 'feature' },
      'team_source' => 'custom_field', 'team_field_id' => @team_field.id.to_s,
      'pi_field_id' => @pi_field.id.to_s, 'iteration_source' => 'versions', 'refresh_interval' => '0',
      'dependency_relation_type' => @relation_type,
      'pi_start_dates' => { '0' => { 'pi' => PI, 'date' => '2026-11-02' } } }
  end

  def context = PiBoardContext.new(@project)
  def pi = context.pi(PI)
  def grid(user = User.current) = PiBoardGrid.new(context, pi, PiBoardScope.new(@project, user))

  # A task of the board: planned for the iteration (planned) or unplanned, in a team
  # or without one; other_pi puts it in an iteration of another PI, so not on this board.
  def task(subject: 'Task', team: nil, planned: true, other_pi: false)
    version = if other_pi
                @other_version
              else
                (planned ? @version : nil)
              end
    values = team ? { @team_field.id.to_s => team } : {}
    Issue.generate!(project: @project, tracker: @task_tracker, subject: subject, author: User.find(1),
                    fixed_version_id: version&.id, custom_field_values: values)
  end

  def relate(from, to, type = 'precedes')
    IssueRelation.create!(issue_from: from, issue_to: to, relation_type: type)
  end

  # A member of the project with exactly these permissions.
  def user_with(*permissions)
    user = User.generate!
    User.add_to_project(user, @project, Role.generate!(permissions: permissions))
    user
  end
end

module PiBoardDependencySupport
  def with_dependency_board(relation_type: 'precedes')
    board = PiBoardDependencyBoard.new(relation_type: relation_type)
    User.current = User.find(1)
    with_settings(plugin_redmine_pi_board: board.settings) { yield board }
  end
end
