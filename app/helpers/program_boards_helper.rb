module ProgramBoardsHelper
  def pi_board_pi_label(pi)
    "#{pi.name} (#{format_date(pi.start_date)} – #{format_date(pi.end_date)})"
  end

  # The task's estimate with its unit, e.g. "8:00 h", or nil without one. An
  # unfinished task with a remaining estimate shows both, e.g. "6:00 / 8:00 h".
  def pi_board_estimate(task)
    estimate = @context.estimate_of(task)
    return unless estimate

    remaining = @context.remaining_estimate_of(task) unless task.closed?
    if remaining
      l(:label_f_hour_short, value: "#{format_hours(remaining)} / #{format_hours(estimate)}")
    else
      l_hours_short(estimate)
    end
  end
  
  # The name of a card's priority, only when it differs from the default one.
  def pi_board_priority(task)
    return unless task.priority

    @pi_board_default_priority = IssuePriority.default unless defined?(@pi_board_default_priority)
    task.priority.name unless task.priority == @pi_board_default_priority
  end
end
