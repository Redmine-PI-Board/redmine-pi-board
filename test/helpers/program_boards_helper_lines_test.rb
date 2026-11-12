require_relative '../test_helper'

# Which dependency lines are drawn as violated (PB-607): conflicts by iteration
# (PB-603) and forecast early starts (PB-606 AC4a), but no other finding.
class ProgramBoardsHelperLinesTest < Redmine::HelperTest
  include ProgramBoardsHelper

  Dependencies = Struct.new(:conflicts)
  Forecast = Struct.new(:findings)
  Grid = Struct.new(:dependencies, :forecast)

  def dependency(from, to)
    PiBoardDependencies::Dependency.new(relation: nil, predecessor: Issue.find(from), dependent: Issue.find(to))
  end

  def test_conflicts_and_early_starts_are_flagged
    early = PiBoardForecast::EarlyStart.new(task: Issue.find(3), start_date: Date.today,
                                            predecessor: Issue.find(2), predecessor_end: Date.today)
    late = PiBoardForecast::LateEnd.new(task: Issue.find(5), end_date: Date.today, limit: nil)
    grid = Grid.new(Dependencies.new([dependency(1, 2)]), Forecast.new([early, late]))

    assert_equal Set[[1, 2], [2, 3]], pi_board_flagged_dependencies(grid)
  end

  def test_nothing_is_flagged_without_findings
    assert_empty pi_board_flagged_dependencies(Grid.new(Dependencies.new([]), Forecast.new([])))
  end
end
