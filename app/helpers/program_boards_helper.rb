module ProgramBoardsHelper
  # AC1/AC2: "6.00 / 8.00 h" für offene Issues mit Fortschritt, sonst "8.00 h"
  def pi_board_estimate_text(issue)
    return nil if issue.estimated_hours.nil?

    remaining = pi_board_remaining_hours(issue)
    if remaining
      "#{format_hours(remaining)} / #{l_hours(issue.estimated_hours)}"
    else
      l_hours(issue.estimated_hours)
    end
  end

  # Abgeleitet aus % erledigt, kein eigenes Feld in Redmine.
  def pi_board_remaining_hours(issue)
    return nil if issue.closed? || issue.estimated_hours.nil?

    ratio = issue.done_ratio.to_i
    return nil unless ratio.positive? && ratio < 100

    (issue.estimated_hours * (100 - ratio) / 100.0).round(2)
  end

  # AC4: Warnungen der Planprüfung (PB-801)
  def pi_board_warnings(issue)
    PiBoardPlanCheck.warnings_for(issue)
  end
end