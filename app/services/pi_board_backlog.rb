# frozen_string_literal: true

# The PI backlog (PB-404): the PI-Features of the PI in rank order, each with its
# open tasks without an iteration, also in rank order. Tasks whose parent is no
# listed feature are in a last group. The features are those of the feature panel
# (PiBoardFeatures), so spillovers are in the backlog too, marked with their PI.
# Before the PI starts, each group also lists the expected spillovers of its
# feature from the previous PI (PB-704).
class PiBoardBacklog
  # entry: a PiBoardFeatures::Entry, nil for the tasks without a listed feature.
  Group = Data.define(:entry, :tasks, :spillovers)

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
    spillovers = @grid.expected_spillovers
    by_parent = cards.group_by(&:parent_id)
    spillovers_by_parent = spillovers.group_by(&:parent_id)
    entries = @features.entries
    groups = entries.map do |entry|
      Group.new(entry: entry, tasks: by_parent.fetch(entry.issue.id, []),
                spillovers: spillovers_by_parent.fetch(entry.issue.id, []))
    end
    listed = entries.to_set { |entry| entry.issue.id }
    others = Group.new(entry: nil, tasks: cards.reject { |card| listed.include?(card.parent_id) },
                       spillovers: spillovers.reject { |task| listed.include?(task.parent_id) })
    groups << others if others.tasks.any? || others.spillovers.any?
    groups
  end
end
