# frozen_string_literal: true

require_relative '../test_helper'

# A small, fully configured board in a fresh project, for tests that need cards,
# iterations and the rank field. Use it through with_pi_board.
class PiBoardTestBoard
  PI = '2026-PI4'
  attr_reader :project, :rank_field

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
    @versions = [1, 2].map do |n|
      Version.create!(project: @project, name: "#{PI}-I#{n}", status: 'open',
                      effective_date: Date.new(2026, 11, 13) + ((n - 1) * 14))
    end
  end

  def settings
    { 'tracker_roles' => { @task_tracker.id.to_s => 'task', @feature_tracker.id.to_s => 'feature' },
      'team_source' => 'custom_field', 'team_field_id' => @team_field.id.to_s,
      'pi_field_id' => @pi_field.id.to_s, 'rank_field_id' => (@rank_field ? @rank_field.id.to_s : ''),
      'iteration_source' => 'versions', 'refresh_interval' => '0',
      'pi_start_dates' => { '0' => { 'pi' => PI, 'date' => '2026-11-02' } } }
  end

  def context = PiBoardContext.new(@project)
  def pi = context.pi(PI)
  def version(number) = @versions[number - 1]
  def iteration(number) = pi.iterations.find { |i| i.number == number }
  def grid = PiBoardGrid.new(context, pi, PiBoardScope.new(@project))

  # The cards of the "No team" row in iteration 1 or 2 (nil: Unplanned), in order.
  def cards(number = nil)
    grid.cards(nil, number && iteration(number))
  end

  # A task in the "No team" row, planned for iteration 1 or 2 (nil: Unplanned).
  def task(subject: 'Task', rank: nil, priority: nil, iteration: nil)
    values = {}
    values[@rank_field.id.to_s] = rank.to_s if rank && @rank_field
    Issue.generate!({ project: @project, tracker: @task_tracker, subject: subject, author: User.find(1),
                      priority: priority && IssuePriority.find_by!(name: priority),
                      fixed_version_id: iteration && version(iteration).id,
                      custom_field_values: values }.compact)
  end

  def rank(issue)
    value = issue.reload.custom_field_value(@rank_field)
    Float(value) if value.present?
  end
end

module PiBoardTestSupport
  def with_pi_board(rank: true)
    board = PiBoardTestBoard.new(rank: rank)
    User.current = User.find(1)
    with_settings(plugin_redmine_pi_board: board.settings) { yield board }
  end
end
