# The PI backlog (PB-404): the PI-Features of the PI in rank order, each with its
# open tasks without an iteration, also in rank order. Tasks whose parent is no
# listed feature are in a last group. The features are those of the feature panel
# (PiBoardFeatures), so spillovers are in the backlog too, marked with their PI.
class PiBoardBacklog
  # entry: a PiBoardFeatures::Entry, nil for the tasks without a listed feature.
  Group = Data.define(:entry, :tasks)

  def initialize(features, grid)
    @features = features
    @grid = grid
  end

  def groups
    @groups ||= build_groups
  end

  private

  def build_groups
    cards = @grid.backlog_cards
    by_parent = cards.group_by(&:parent_id)
    entries = @features.entries
    groups = entries.map { |entry| Group.new(entry: entry, tasks: by_parent.fetch(entry.issue.id, [])) }
    listed = entries.map { |entry| entry.issue.id }
    others = cards.reject { |card| listed.include?(card.parent_id) }
    groups << Group.new(entry: nil, tasks: others) if others.any?
    groups
  end
end
