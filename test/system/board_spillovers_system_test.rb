# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# Carrying a spillover over from the board as a follow-up task (the setting "Carry-over mode");
# moving it is tested in board_card_system_test.rb.
class BoardSpilloversSystemTest < PiBoardSystemCase
  # Answers every confirmation the page asks with yes or no and keeps the questions; how many the
  # board asks is not what these tests are about.
  def answer_confirmations(answer)
    execute_script(<<~JS, answer)
      const answer = arguments[0];
      window.piBoardAsked = [];
      window.confirm = (message) => { window.piBoardAsked.push(message); return answer; };
    JS
  end

  def test_a_follow_up_is_created_only_after_the_user_confirms_it
    with_backlog_board do |board|
      closed = IssueStatus.where(is_closed: true).first
      settings = board.settings.merge('carry_over_mode' => 'follow_up', 'carry_over_close_status_id' => closed.id.to_s)
      with_settings(plugin_redmine_pi_board: settings) do
        task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread', estimate: 8)
        open_board(board)

        answer_confirmations(false)
        card(task).find('.pi-card__carry-over').click
        assert_includes evaluate_script('window.piBoardAsked'), "Close ##{task.id} in its iteration and create a follow-up task in #{board.version(2).name}?"
        assert_no_selector '.pi-card--saving'
        assert_not task.reload.closed?
        assert_nil IssueRelation.find_by(issue_from_id: task.id)

        answer_confirmations(true)
        card(task).find('.pi-card__carry-over').click

        assert_selector "#{cell('Alpha', board.version(2))} .pi-card .pi-card__subject", text: 'Bake the bread (continued)'
        task.reload
        assert_equal [closed, board.version(1)], [task.status, task.fixed_version]
        assert_equal IssueRelation::TYPE_DUPLICATES, IssueRelation.find_by!(issue_from_id: task.id).relation_type
      end
    end
  end
end
