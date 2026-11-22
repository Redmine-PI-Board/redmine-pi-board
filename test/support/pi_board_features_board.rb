# frozen_string_literal: true

require_relative '../test_helper'

# A fully configured board for the feature panel tests: a PI with two
# iterations, a task and a feature tracker, and helpers to create features and
# tasks in it. Use it through with_features_board.
class PiBoardFeaturesBoard
  PI = '2026-PI4'
  OTHER_PI = '2026-PI5'
  attr_reader :project

  def initialize
    @task_tracker = Tracker.find(1)
    @feature_tracker = Tracker.find(2)
    @project = Project.generate!
    @project.trackers = [@task_tracker, @feature_tracker]
    @project.enable_module!(:program_board)
    @team_field = custom_field('Team', 'list', possible_values: %w[Alpha Beta])
    @pi_field = custom_field('PI', 'string')
    @versions = { 1 => version(PI, 1, Date.new(2026, 11, 13)),
                  2 => version(PI, 2, Date.new(2026, 11, 27)),
                  :other => version(OTHER_PI, 1, Date.new(2027, 1, 15)) }
  end

  def settings
    { 'tracker_roles' => { @task_tracker.id.to_s => 'task', @feature_tracker.id.to_s => 'feature' },
      'team_source' => 'custom_field', 'team_field_id' => @team_field.id.to_s,
      'pi_field_id' => @pi_field.id.to_s, 'iteration_source' => 'versions', 'refresh_interval' => '0',
      'pi_start_dates' => { '0' => { 'pi' => PI, 'date' => '2026-11-02' } } }
  end

  # A PI-Feature planned for pi (nil: no PI); secret makes it private.
  def feature(subject: 'Feature', pi: PI, secret: false)
    values = pi ? { @pi_field.id.to_s => pi } : {}
    Issue.generate!(project: @project, tracker: @feature_tracker, subject: subject, author: User.find(1),
                    is_private: secret, custom_field_values: values)
  end

  # A task of the feature, planned for iteration 1 or 2, for an iteration of the
  # other PI (other_pi), or unplanned. closed closes it afterwards.
  def task(parent: nil, subject: 'Task', estimate: nil, iteration: nil, other_pi: false, closed: false)
    version = other_pi ? @versions[:other] : iteration && @versions[iteration]
    issue = Issue.generate!({ project: @project, tracker: @task_tracker, subject: subject,
                              author: User.find(1), parent_issue_id: parent&.id,
                              estimated_hours: estimate, fixed_version_id: version&.id }.compact)
    Issue.where(id: issue.id).update_all(status_id: IssueStatus.where(is_closed: true).first.id) if closed
    issue.reload
  end

  def features(user = User.current)
    context = PiBoardContext.new(@project)
    pi = context.pi(PI)
    scope = PiBoardScope.new(@project, user)
    PiBoardFeatures.new(context, pi, scope, PiBoardGrid.new(context, pi, scope))
  end

  private

  def custom_field(name, format, extra = {})
    IssueCustomField.create!({ name: name, field_format: format, is_for_all: true,
                               tracker_ids: [@task_tracker.id, @feature_tracker.id] }.merge(extra))
  end

  def version(pi, number, due)
    Version.create!(project: @project, name: "#{pi}-I#{number}", status: 'open', effective_date: due)
  end
end

module PiBoardFeaturesSupport
  def with_features_board
    board = PiBoardFeaturesBoard.new
    User.current = User.find(1)
    with_settings(plugin_redmine_pi_board: board.settings) { yield board }
  end
end
