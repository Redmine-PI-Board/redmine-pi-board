# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_state_support'

# An update by changes builds its parts from the cards they depend on, and
# not from more (PiBoardStateUpdate#needed): a card without an assignee or
# without an iteration has no forecast, so no other card of its lane is needed.
# What an update built is the number of cards its notification reports.
class BoardStateNeededTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardStateSupport

  def setup
    @request.session[:user_id] = 1
    setup_state_cache
  end

  def teardown
    teardown_state_cache
  end

  # The unassigned cards of another team in the same iteration are neither in
  # the changed card's cell nor in its lane of the people view.
  def test_a_change_to_an_unassigned_card_builds_no_unassigned_card_of_another_team
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha')
      2.times { board.task(iteration: 1, team: 'Beta') }
      data = refresh(board)
      task.reload.update!(subject: 'Changed meanwhile')

      answer = nil
      assert_equal [1], built_cards { answer = refresh(board, data['version']) }
      assert_equal 'Changed meanwhile', answer['delta']['cards'][task.id.to_s]['subject']
    end
  end

  # The team view shows no team loads of people: the assigned cards of another
  # team in the same iteration are not needed.
  def test_a_change_in_the_team_view_builds_no_assigned_card_of_another_team
    with_backlog_board do |board|
      anna, bert = board.member, board.member
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna)
      2.times { board.task(iteration: 1, team: 'Beta', assignee: bert) }
      data = refresh(board)
      task.reload.update!(subject: 'Changed meanwhile')

      answer = nil
      assert_equal [1], built_cards { answer = refresh(board, data['version']) }
      assert_equal 'Changed meanwhile', answer['delta']['cards'][task.id.to_s]['subject']
    end
  end

  # An unplanned dependency partner is built itself (its dependency line needs
  # it), but not the other unplanned cards of its assignee.
  def test_an_unplanned_partner_is_built_without_the_other_unplanned_cards_of_its_assignee
    with_backlog_board do |board|
      anna = board.member
      task = board.task(iteration: 1, team: 'Alpha', assignee: anna)
      partner = board.task(team: 'Alpha', assignee: anna)
      2.times { board.task(team: 'Beta', assignee: anna) }
      IssueRelation.create!(issue_from: task, issue_to: partner, relation_type: 'precedes')
      data = refresh(board)
      task.reload.update!(subject: 'Changed meanwhile')

      answer = nil
      assert_equal [2], built_cards { answer = refresh(board, data['version']) }
      assert_equal 'Changed meanwhile', answer['delta']['cards'][task.id.to_s]['subject']
      assert_includes answer['delta']['cards'].keys, partner.id.to_s
    end
  end

  private

  # The number of cards of each update while the block runs.
  def built_cards(&)
    cards = []
    ActiveSupport::Notifications.subscribed(->(*, payload) { cards << payload[:cards] }, 'update.pi_board', &)
    cards
  end
end
