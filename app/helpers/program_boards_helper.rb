module ProgramBoardsHelper
  def pi_board_pi_label(pi)
    "#{pi.name} (#{format_date(pi.start_date)} – #{format_date(pi.end_date)})"
  end

  # Efforts in days with the unit, e.g. "0.5 d"; several are compared as in
  # "6 / 8 d". At most two decimals, in the user's number format.
  def pi_board_days(*days)
    numbers = days.map { |value| number_with_precision(value, precision: 2, strip_insignificant_zeros: true) }
    l(:label_pi_board_days, value: numbers.join(' / '))
  end

  # What is wrong with a card in the plan, as texts for the user.
  def pi_board_warnings(grid, task)
    grid.dependencies.conflicts_of(task).map { |conflict| pi_board_conflict_text(conflict, task) }
  end

  # A dependency conflict as seen from one of its two cards.
  def pi_board_conflict_text(conflict, task)
    if conflict.dependent == task
      l(:text_pi_board_conflict_depends_on, id: conflict.predecessor.id,
                                            iteration: @context.iteration_of(conflict.predecessor).name)
    else
      l(:text_pi_board_conflict_needed_by, id: conflict.dependent.id,
                                           iteration: @context.iteration_of(conflict.dependent).name)
    end
  end

  # The task's estimate, e.g. "1 d", or nil without one. An unfinished task
  # with a remaining estimate shows both, e.g. "0.75 / 1 d".
  def pi_board_estimate(task)
    estimate = @context.estimate_of(task)
    return unless estimate

    remaining = @context.remaining_estimate_of(task) unless task.closed?
    pi_board_days(*[remaining, estimate].compact)
  end
end
