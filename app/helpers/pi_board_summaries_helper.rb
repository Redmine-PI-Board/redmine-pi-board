# frozen_string_literal: true

# The words of the PI summary.
module PiBoardSummariesHelper
  # What stands below a PI-Feature: its state, how far its tasks are, and why it is not in an iteration if it is not.
  # "Completed" alone means that all its tasks are closed.
  def pi_board_summary_state(entry)
    parts = [l(:"label_pi_board_feature_state_#{entry.state}")]
    if entry.total.zero?
      parts << l(:text_pi_board_summary_no_tasks)
    elsif entry.closed < entry.total || !entry.completed?
      parts << l(:label_pi_board_summary_progress, closed: entry.closed, total: entry.total)
    end
    parts << l(:text_pi_board_summary_unplanned, count: entry.unplanned) if entry.unplanned.positive?
    parts << pi_board_summary_elsewhere(entry) if entry.iteration_id.nil?
    parts.compact.join(', ')
  end

  # When or where a PI-Feature outside the iterations ends, nil if nobody knows.
  def pi_board_summary_elsewhere(entry)
    if entry.last_iteration
      l(:text_pi_board_summary_last_planned, iteration: entry.last_iteration.name)
    elsif entry.done_on
      l(entry.closed.zero? ? :text_pi_board_summary_closed : :text_pi_board_summary_last_done, date: format_date(entry.done_on))
    end
  end
end
