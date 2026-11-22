# frozen_string_literal: true

require_relative '../test_helper'

# IAEDP-162: days as people type them, the same everywhere on the board.
class PiBoardDaysTest < ActiveSupport::TestCase
  def test_reads_a_number_with_a_point_or_a_comma
    assert_equal [2.0, 1.5, 0.5, 3.0], ['2', '1.5', '0,5', ' 3 '].map { |text| PiBoardDays.parse(text) }
  end

  def test_anything_else_is_no_number_of_days
    assert_equal [nil] * 6, ['', nil, 'two', '2 days', '-1', '1.'].map { |text| PiBoardDays.parse(text) }
  end

  def test_blank_is_not_invalid
    assert_not PiBoardDays.invalid?('  ')
    assert_not PiBoardDays.invalid?('1,5')
    assert PiBoardDays.invalid?('two')
  end
end
