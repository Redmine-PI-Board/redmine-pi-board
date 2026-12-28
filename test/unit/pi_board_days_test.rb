# frozen_string_literal: true

require_relative '../test_helper'

# Days as people type them, the same everywhere on the board.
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

  def test_the_zero_before_the_decimal_mark_can_be_left_out
    assert_equal [0.5, 0.5, 0.33], ['.5', ',5', ' .33 '].map { |text| PiBoardDays.parse(text) }
    assert_equal [nil] * 4, ['.', ',', '-.5', '1.,5'].map { |text| PiBoardDays.parse(text) }
  end

  def test_more_than_two_decimals_are_too_fine
    assert_equal [true] * 3, ['0.333', '1,125', '.005'].map { |text| PiBoardDays.too_fine?(text) }
    assert_equal [false] * 6, ['0.33', '1,1', '.29', '0.500', '', 'two'].map { |text| PiBoardDays.too_fine?(text) }
  end

  def test_a_sum_is_exact_and_without_the_noise_of_floating_point_numbers
    assert_equal 0.3, PiBoardDays.sum([0.1, 0.1, 0.1])
    assert_equal 2.23, PiBoardDays.sum([0.5, 0.5, nil, 0.9, 0.33])
    assert_equal 1.0, PiBoardDays.sum([0.125] * 8), 'eight tasks of an hour are a day'
    assert_equal 0.0, PiBoardDays.sum([])
  end
end
