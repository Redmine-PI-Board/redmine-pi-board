require File.expand_path('../../test_helper', __FILE__)

class PiBoardProgramIncrementTest < ActiveSupport::TestCase
  fixtures :projects

  TODAY = Date.new(2026, 10, 29)

  def pi(name, from, to)
    PiBoardProgramIncrement.new(project_id: 1, name: name, start_date: from, end_date: to)
  end

  # --- PB-104: Standardauswahl ---

  def test_default_is_the_pi_containing_today
    past = pi('Past', TODAY - 100, TODAY - 50)
    current = pi('Current', TODAY - 10, TODAY + 40)
    future = pi('Future', TODAY + 60, TODAY + 100)

    assert_equal current, PiBoardProgramIncrement.default_among([past, current, future], TODAY)
  end

  def test_default_includes_first_and_last_day
    on_start = pi('Starts today', TODAY, TODAY + 30)
    on_end = pi('Ends today', TODAY - 30, TODAY)

    assert_equal on_start, PiBoardProgramIncrement.default_among([on_start], TODAY)
    assert_equal on_end, PiBoardProgramIncrement.default_among([on_end], TODAY)
  end

  def test_default_is_next_future_pi_when_none_is_current
    past = pi('Past', TODAY - 100, TODAY - 50)
    later = pi('Later', TODAY + 120, TODAY + 160)
    next_up = pi('Next', TODAY + 20, TODAY + 60)

    assert_equal next_up, PiBoardProgramIncrement.default_among([past, later, next_up], TODAY)
  end

  def test_default_is_nil_when_only_past_pis_exist
    past = pi('Past', TODAY - 100, TODAY - 50)

    assert_nil PiBoardProgramIncrement.default_among([past], TODAY)
  end

  def test_default_is_nil_without_pis
    assert_nil PiBoardProgramIncrement.default_among([], TODAY)
  end

  def test_default_prefers_earliest_start_among_overlapping_current_pis
    early = pi('Early', TODAY - 20, TODAY + 10)
    late = pi('Late', TODAY - 5, TODAY + 30)

    assert_equal early, PiBoardProgramIncrement.default_among([late, early], TODAY)
  end

  # --- Validierung ---

  def test_valid_pi
    assert pi('PI 1', TODAY, TODAY + 70).valid?
  end

  def test_name_is_required
    assert_not pi('', TODAY, TODAY + 70).valid?
  end

  def test_end_date_must_not_be_before_start_date
    invalid = pi('PI 1', TODAY, TODAY - 1)

    assert_not invalid.valid?
    assert invalid.errors[:end_date].any?
  end

  # --- PB-204: Iterationen in der richtigen Reihenfolge ---

  def test_iterations_are_ordered_by_position_then_start_date
    program_increment = PiBoardProgramIncrement.create!(project_id: 1, name: 'PI 1',
                                                        start_date: TODAY, end_date: TODAY + 70)
    PiBoardIteration.create!(program_increment_id: program_increment.id, name: 'Second', position: 2,
                             start_date: TODAY + 14, end_date: TODAY + 27)
    PiBoardIteration.create!(program_increment_id: program_increment.id, name: 'First', position: 1,
                             start_date: TODAY, end_date: TODAY + 13)

    assert_equal %w[First Second], program_increment.reload.iterations.map(&:name)
  end

  def test_iteration_requires_end_date_not_before_start_date
    program_increment = PiBoardProgramIncrement.create!(project_id: 1, name: 'PI 1',
                                                        start_date: TODAY, end_date: TODAY + 70)
    iteration = PiBoardIteration.new(program_increment_id: program_increment.id, name: 'Bad',
                                     start_date: TODAY, end_date: TODAY - 1)

    assert_not iteration.valid?
  end

  def test_destroying_a_pi_destroys_its_iterations
    program_increment = PiBoardProgramIncrement.create!(project_id: 1, name: 'PI 1',
                                                        start_date: TODAY, end_date: TODAY + 70)
    PiBoardIteration.create!(program_increment_id: program_increment.id, name: 'It', position: 1,
                             start_date: TODAY, end_date: TODAY + 13)

    assert_difference 'PiBoardIteration.count', -1 do
      program_increment.destroy
    end
  end
end