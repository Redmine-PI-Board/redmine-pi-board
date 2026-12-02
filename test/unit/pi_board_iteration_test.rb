# frozen_string_literal: true

require_relative '../test_helper'

# An iteration of the plugin's own calendar.
class PiBoardIterationTest < ActiveSupport::TestCase
  def iteration(**attrs)
    PiBoardIteration.new({ pi: '2026-PI4', number: 1, end_date: '2026-11-13' }.merge(attrs))
  end

  def test_is_named_like_an_iteration_version_and_open_unless_locked
    record = iteration(number: 2)
    assert_equal '2026-PI4-I2', record.name
    assert record.open?, 'open by default'
    record.locked = true
    assert_not record.open?
  end

  def test_needs_a_pi_a_positive_number_and_an_end_date
    record = PiBoardIteration.new
    assert_not record.valid?
    assert_includes record.errors.attribute_names, :pi
    assert_includes record.errors.attribute_names, :end_date
    assert_not iteration(number: 0).valid?
    assert_not iteration(number: 1.5).valid?
    assert iteration(start_date: nil).valid?, 'the start date is optional'
  end

  def test_a_pi_has_each_number_once
    iteration.save!
    assert_not iteration.valid?
    assert iteration(pi: '2026-PI5').valid?
  end

  def test_ends_on_or_after_its_start
    assert iteration(start_date: '2026-11-13').valid?
    record = iteration(start_date: '2026-11-14')
    assert_not record.valid?
    assert_equal ['End date must be greater than start date'], record.errors.full_messages
  end

  def test_a_date_must_be_a_date
    record = iteration(start_date: '2026-13-45')
    assert_not record.valid?
    assert_includes record.errors.attribute_names, :start_date
  end
end
