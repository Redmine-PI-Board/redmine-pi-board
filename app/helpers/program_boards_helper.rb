module ProgramBoardsHelper
  def pi_board_pi_label(pi)
    "#{pi.name} (#{format_date(pi.start_date)} – #{format_date(pi.end_date)})"
  end

  # The task's estimate with its unit, e.g. "8:00 h", or nil without one.
  def pi_board_estimate(task)
    estimate = @context.estimate_of(task)
    l_hours_short(estimate) if estimate
  end
end
