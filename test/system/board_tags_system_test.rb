# frozen_string_literal: true

require_relative '../support/pi_board_system_case'
require_relative '../support/pi_board_tags_support'

# The tags of a card in the browser: a few on the card, the others in a tooltip.
class BoardTagsSystemTest < PiBoardSystemCase
  include PiBoardTagsSupport

  def height(task) = card(task).evaluate_script('this.getBoundingClientRect().height')

  def test_a_card_shows_three_tags_and_the_others_in_a_tooltip_that_leaves_its_height
    with_backlog_board do |board|
      many = board.task(iteration: 1, team: 'Alpha', subject: 'Many tags')
      few = board.task(iteration: 1, team: 'Alpha', subject: 'Few tags')

      with_tags({ many.id => %w[e d c b a], few.id => %w[x y] }) do
        open_board(board)

        assert_equal %w[a b c +2], card(many).all('.pi-card__tag').map(&:text)
        assert_equal %w[x y], card(few).all('.pi-card__tag').map(&:text)
        assert_nil card(few).find('.pi-card__tags')['data-tip']
        before = height(many)

        card(many).find('.pi-card__tags').hover
        assert_selector '#pi-board-tip', visible: true, exact_text: 'd, e'
        assert_equal before, height(many)

        find('body').send_keys(:escape)
        assert_no_selector '#pi-board-tip', visible: true
        execute_script('arguments[0].focus()', card(many).find('.pi-card__tags'))
        assert_selector '#pi-board-tip', visible: true, exact_text: 'd, e'
        assert_equal before, height(many)
      end
    end
  end

  def test_without_the_tags_plugin_the_board_shows_no_tags
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')

      with_tags({ task.id => %w[a b] }, present: false) do
        open_board(board)

        assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__subject", text: 'Bake the bread'
        assert_no_selector '.pi-card__tags, .pi-card__tag', visible: :all
      end
    end
  end
end
