# frozen_string_literal: true

require_relative '../../support/pi_board_system_case'
require_relative '../../support/pi_board_scenario_steps'

# Two Product Owners plan on the same board at the same time, each in their own browser: Mara for team
# Alpha, Ben for team Beta. What one moves the other sees after a refresh, and when both move the same
# card, the second move is refused and nothing the first one did is overwritten.
class TwoPlannersScenarioTest < PiBoardSystemCase
  include PiBoardScenarioSteps

  def test_two_planners_see_each_others_moves_and_cannot_overwrite_them
    travel_to Time.zone.local(2026, 11, 16, 9) # Iteration Planning of the second iteration
    with_backlog_board do |board|
      # Given the board with a task of each team in the second iteration, and the third iteration
      i2 = board.version(2)
      i3 = Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I3", effective_date: Date.new(2026, 12, 11))
      mara = person(board, 'Mara Keller', 'Product Owner')
      ben = person(board, 'Ben Meier', 'Product Owner')
      dough = board.task(iteration: 2, team: 'Alpha', subject: 'Bake the dough', estimate: 8)
      shop = board.task(iteration: 2, team: 'Beta', subject: 'Open the shop', estimate: 8)
      # And Mara and Ben have the board open
      open_board(board, user: mara)
      as_ben { open_board(board, user: ben) }

      # When Mara moves her task into the third iteration
      move(dough, to: cell('Alpha', i3))

      # Then Ben's board shows it there after a refresh
      as_ben do
        assert_selector card_in('Alpha', i2, dough)
        refresh
        assert_selector card_in('Alpha', i3, dough)
        assert_no_selector card_in('Alpha', i2, dough)
      end

      # When both move the shop's task, Mara first
      move(shop, to: cell('Beta', i3))
      # And then Ben, whose board does not show Mara's move yet
      as_ben do
        assert_selector card_in('Beta', i2, shop)
        drag(shop, cell('Alpha', i2))

        # Then his move is refused, and he is told who changed what
        assert_selector '.pi-board-message', visible: true, text: "Mara Keller changed ##{shop.id} meanwhile"
        assert_selector '.pi-board-message', visible: true, text: "from #{i2.name} to #{i3.name}"
        # And his board shows Mara's move
        assert_selector card_in('Beta', i3, shop)
        assert_no_selector card_in('Alpha', i2, shop)
      end

      # And Redmine keeps Mara's change and has none by Ben
      assert_redmine_shows(shop, 'Target version' => i3.name, 'Team' => 'Beta')
      assert_changed_by(mara, "Target version changed from #{i2.name} to #{i3.name}")
      assert_no_change_by(ben)
    end
  end

  private

  def as_ben(&) = using_session('ben', &)
end
