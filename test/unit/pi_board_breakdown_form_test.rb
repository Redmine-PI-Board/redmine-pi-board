# frozen_string_literal: true

require_relative '../test_helper'

# What the script of the breakdown form does cannot be run here (the repository has no browser
# tests), so these tests pin what PB-308 promises: separate fields, Enter in every field, the
# focus in the name afterwards, and the type kept. How it feels is checked by hand.
class PiBoardBreakdownFormTest < ActiveSupport::TestCase
  def script = File.read(File.expand_path('../../assets/javascripts/pi_board_breakdown.js', __dir__))

  def test_the_name_and_the_estimate_are_sent_apart
    assert_includes script, "body.set('subject'"
    assert_includes script, "body.set('days'"
    assert_not_includes script, "body.set('line'"
  end

  def test_enter_in_the_type_list_adds_the_task
    assert_includes script, 'requestSubmit()'
  end

  def test_after_adding_the_focus_is_in_the_name_and_the_type_stays
    assert_includes script, 'name.focus()'
    assert_not_includes script, 'tracker.value ='
  end
end
