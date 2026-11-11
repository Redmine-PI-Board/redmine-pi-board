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
  # The dependencies between the cards of the grid, as [predecessor, successor]
  # pairs of issue numbers, for the board to draw its lines. Only pairs of two
  # cards on the board. The dependencies come from PiBoardDependencies, so they
  # are of the configured relation type and only what the user may see.
  def pi_board_dependency_pairs(grid, dependencies)
    cards = grid.all_cards
    ids = cards.map(&:id).to_set
    pairs = cards.flat_map do |card|
      dependencies.successors(card).filter_map { |link| [card.id, link.issue.id] if ids.include?(link.issue.id) }
    end
    ERB::Util.json_escape(pairs.uniq.to_json)
  end

  # Hours as working days, e.g. "2 d" or "1.5 d" (8 hours are a day).
  def pi_board_days(hours)
    return unless hours

    l(:label_pi_board_days, value: format('%g', (hours / @context.settings.hours_per_day).round(2)))
  end
end
