require_relative '../test_helper'

class PiBoardTaskLineTest < ActiveSupport::TestCase
  def parse(line)
    result = PiBoardTaskLine.parse(line)
    result && [result.subject, result.days]
  end

  def test_the_last_number_is_the_estimate_in_days
    assert_equal ['Login with Apple', 2.0], parse('Login with Apple 2')
  end

  def test_a_number_in_the_name_stays_in_the_name
    assert_equal ['Phase 2', 3.0], parse('Phase 2 3')
  end

  def test_decimal_comma_and_point_are_accepted
    assert_equal ['Fix', 1.5], parse('Fix 1,5')
    assert_equal ['Fix', 0.5], parse('Fix 0.5')
  end

  def test_a_line_without_an_estimate_is_no_task
    assert_nil parse('No estimate')
    assert_nil parse('2')
    assert_nil parse('')
    assert_nil parse(nil)
    assert_nil parse('Negative -1')
  end
end
