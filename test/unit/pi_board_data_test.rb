# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The board as data, built without a request or a view. What each part
# says is tested through the board's page in test/functional; here: the parts
# themselves, which are the contract with the scripts, the paths and what a
# viewer gets.
class PiBoardDataTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  DATA_PARTS = [:assignees, :backlog, :columns, :dependency_pairs, :editable, :milestones, :people, :plan_check,
                :rankable, :rows, :tags_shown, :texts, :trackers, :urls].freeze
  CARD_PARTS = %w[assignee assignee_id assignee_initials carry_over cautions closed color days dependencies estimate
                  findings forecast id iteration iteration_id lock_version overlap priority spillover status subject tags warnings].freeze
  FEATURE_PARTS = %w[cards color elsewhere id issue_priority lock_version pi planned priority priority_key
                     project project_id spillover stats subject sums task_ids].freeze

  # { data:, parts: } of the board, worked out from a snapshot as its state does it.
  def build(board, script_name: '', **params)
    view = PiBoardView.new(board.project, { pi: PiBoardBacklogBoard::PI }.merge(params), current_pi: false)
    PiBoardData.new(view.of(PiBoardSnapshot.new(view.context, view.pi, view.scope)), PiBoardUrls.new(script_name)).build
  end

  # A new part needs the scripts that read it and docs/developers.md, "The board's data".
  def test_the_data_has_the_parts_the_scripts_draw
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature, iteration: 1, team: 'Alpha', estimate: 8)
      data, parts = build(board).values_at(:data, :parts)

      assert_equal DATA_PARTS, data.keys.sort
      card = JSON.parse(parts["card-#{task.id}"].json)
      assert_equal CARD_PARTS, card.keys.sort
      assert_equal '1 d', card['estimate']
      assert_equal FEATURE_PARTS, JSON.parse(parts["feature-#{feature.id}"].json).keys.sort
    end
  end

  def test_the_paths_are_below_redmines_sub_path
    with_backlog_board do |board|
      urls = build(board, script_name: '/redmine')[:data][:urls]

      assert_equal '/redmine/issues/__ID__', urls[:issue]
      assert_equal "/redmine/projects/#{board.project.identifier}/program_board/issues/__ID__/place", urls[:move]
      assert_equal "/redmine/projects/#{board.project.identifier}/program_board/features/__ID__/tasks", urls[:tasks]
      assert_equal "/redmine/projects/#{board.project.identifier}/program_board/features/__ID__", urls[:feature]
    end
  end

  # An action the user may not take has no URL, so the browser draws no control for it.
  def test_a_viewer_gets_no_urls_for_changes
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      User.current = board.user_with(:view_issues, :view_program_board)
      data = build(board)[:data]

      assert_not data[:editable]
      assert_empty data[:urls].slice(:move, :carry_over, :tasks, :feature, :feature_pi).compact
      assert_equal [[], {}], data.values_at(:assignees, :trackers)
      assert(data[:rows].flat_map { |row| row[:cells] }.none? { |cell| cell[:add_task] })
    end
  end

  # The page carries the data in a script element, which must not end where a user typed so.
  def test_what_users_typed_is_escaped_for_the_page
    with_backlog_board do |board|
      feature = board.feature(subject: '</script><script>alert(1)</script>')
      json = build(board)[:parts]["feature-#{feature.id}"].json

      assert_not_includes json, '<'
      assert_equal feature.subject, JSON.parse(json)['subject']
    end
  end
end
