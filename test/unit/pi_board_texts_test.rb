# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The texts of a board about efforts: days with at most two decimals, in the
# user's number format.
class PiBoardTextsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def test_days_have_at_most_two_decimals_and_are_compared_with_a_slash
    with_backlog_board do |board|
      texts = PiBoardTexts.new(board.context)

      assert_equal '0.5 d', texts.days(0.5)
      assert_equal '6 / 8 d', texts.days(6.0, 8)
      assert_equal '12.35 d', texts.days(12.345)
    end
  end

  def test_days_follow_the_number_format_of_the_language
    with_backlog_board do |board|
      I18n.with_locale(:de) { assert_equal '0,5 d', PiBoardTexts.new(board.context).days(0.5) }
    end
  end

  # An unfinished task with a remaining estimate shows both.
  def test_the_estimate_of_a_task
    with_backlog_board do |board|
      texts = PiBoardTexts.new(board.context)

      assert_equal '1 d', texts.estimate(board.task(estimate: 8))
      assert_nil texts.estimate(board.task)
    end
  end
end
