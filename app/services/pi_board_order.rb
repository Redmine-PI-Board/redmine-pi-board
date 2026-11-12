# The order of issues on the board (PB-604, PB-404): ranked issues first in rank
# order, then those without a rank by priority (highest first) and issue number.
# Used for the cards of a cell, the PI-Features and the tasks of the PI backlog.
class PiBoardOrder
  def self.key(context, issue)
    rank = context.rank_of(issue)
    [rank ? 0 : 1, rank || 0.0, -(issue.priority&.position || 0), issue.id]
  end
end
