# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# Before a PI starts, its board lists the open tasks of the PI before as expected spillovers.
class BoardExpectedSpilloversSystemTest < PiBoardSystemCase
  NEXT_PI = '2026-PI5'

  # The next PI starts in three weeks, whatever day the test runs.
  def with_next_pi(board)
    start = Date.current + 21
    first = Version.create!(project: board.project, name: "#{NEXT_PI}-I1", status: 'open', effective_date: start + 13)
    Version.create!(project: board.project, name: "#{NEXT_PI}-I2", status: 'open', effective_date: start + 27)
    settings = board.settings
    settings['pi_start_dates'] = settings['pi_start_dates'].merge('1' => { 'pi' => NEXT_PI, 'date' => start.to_s })
    with_settings(plugin_redmine_pi_board: settings) { yield first }
  end

  def backlog_card(task) = find("#pi-backlog .pi-card[data-issue-id='#{task.id}']")

  def test_an_expected_spillover_is_listed_marked_and_carried_over_by_a_drop
    with_backlog_board do |board|
      with_next_pi(board) do |first|
        feature = board.feature(subject: 'Checkout')
        task = board.task(parent: feature, subject: 'Pay by card', iteration: 2, team: 'Alpha')
        open_board(board, pi: NEXT_PI)

        find('#pi-side-tab-unplanned').click
        group = find("#pi-backlog .pi-backlog__feature--spillover[data-feature-id='#{feature.id}']")
        group.assert_selector ".pi-card--expected-spillover[data-issue-id='#{task.id}']"
        assert_equal "Expected spillover from #{board.version(2).name}", backlog_card(task).find('.pi-card__spillover').text
        assert_includes group.text, 'Checkout'

        find('#pi-side-tab-features').click
        assert_selector "#pi-board-features .pi-feature--spillover[data-feature-id='#{feature.id}']", text: 'Checkout'

        find('#pi-side-tab-unplanned').click
        target = ".pi-cell[data-team-id='Alpha'][data-iteration-id='#{first.id}'] .pi-cell__cards"
        assert_no_difference 'Issue.count' do
          drag(backlog_card(task), target)
          assert_selector "#{target} .pi-card[data-issue-id='#{task.id}']"
          assert_no_selector '.pi-card--saving'
        end
        assert_equal first.id, task.reload.fixed_version_id
        assert_no_selector "#pi-backlog .pi-card[data-issue-id='#{task.id}']"
        assert_no_selector "#{target} .pi-card__spillover"
      end
    end
  end
end
