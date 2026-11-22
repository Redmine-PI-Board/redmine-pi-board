# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardCellTaskLinksTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def creator(board, user = User.current) = PiBoardTaskCreator.new(board.context, user)
  def team(board, name) = board.context.teams.find { |candidate| candidate.name == name }

  def create(board, feature, **)
    defaults = { subject: 'Login', days: '2', assignee: board.member, team: team(board, 'Alpha'),
                 iteration: board.pi.iterations.first }
    creator(board).create_in_cell(feature, **defaults, **)
  end

  def test_predecessors_become_relations_of_the_new_task
    with_backlog_board do |board|
      feature = board.feature
      earlier = board.task(parent: feature, iteration: 1)

      result = create(board, feature, predecessors: [earlier.id.to_s])

      assert_empty result.errors
      links = PiBoardDependencies.new(board.context, [result.issue]).predecessors(result.issue)
      assert_equal [earlier.id], links.map { |link| link.issue.id }
    end
  end

  def test_a_predecessor_that_cannot_be_linked_leaves_no_task
    with_backlog_board do |board|
      feature = board.feature

      assert_no_difference 'Issue.count' do
        result = create(board, feature, predecessors: ['0'])

        assert_nil result.issue
        assert_equal [I18n.t(:text_pi_board_dependency_failed)], result.errors
      end
    end
  end

  def test_a_user_who_may_not_add_issues_creates_nothing
    with_backlog_board do |board|
      feature = board.feature
      assignee = board.member
      user = board.user_with(:view_issues, :view_program_board, :edit_program_board)

      assert_no_difference 'Issue.count' do
        result = creator(board, user).create_in_cell(feature, subject: 'Login', days: '2', assignee: assignee)

        assert_equal [I18n.t(:text_pi_board_task_forbidden)], result.errors
      end
    end
  end

  def test_required_fields_of_redmine_are_named_and_the_full_form_is_offered
    with_backlog_board do |board|
      feature = board.feature
      IssueCustomField.create!(name: 'Cost center', field_format: 'string', is_required: true,
                               is_for_all: true, tracker_ids: [1])

      assert_no_difference 'Issue.count' do
        result = create(board, feature)

        assert_match(/Cost center/, result.errors.join(' '))
        assert_equal board.project.id, result.prefill[:project_id]
        assert_equal feature.id, result.prefill[:parent_issue_id]
      end
    end
  end

  def test_the_estimate_is_converted_with_the_hours_per_day_setting
    with_backlog_board do |board|
      feature = board.feature
      with_settings(plugin_redmine_pi_board: board.settings.merge('hours_per_day' => '1')) do
        assert_in_delta 2.0, create(board, feature).issue.reload.estimated_hours
      end
    end
  end
end
