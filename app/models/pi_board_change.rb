# frozen_string_literal: true

# One committed change to an issue (or to a relation, recorded once for each of
# its issues) of a project, numbered in order. The boards of the project and its
# parents learn from it, with one cheap query, that something changed since their
# state was built (PiBoardState). It records no content, only which issue
# changed: what a user sees of it is read again with their permissions. Changes
# Redmine makes without callbacks are not recorded; the checks of the state
# (PiBoardChecks) find them.
class PiBoardChange < ApplicationRecord
  # Changes older than this are removed: a board that is further behind is
  # rebuilt anyway.
  KEEP = 1.day
  # How often a process removes the old changes.
  PRUNE_EVERY = 1.hour
  # An entry gets its number before it can be read, so a lower number may appear after a higher one. Whoever has
  # read up to a number therefore also knows how many of the last WINDOW numbers were there.
  WINDOW = 100

  # How far a board has read the log: the latest number and the numbers up to it within the WINDOW.
  Position = Data.define(:number, :numbers) do
    def self.of(numbers)
      latest = numbers.max || 0
      new(number: latest, numbers: numbers.select { |number| number > latest - WINDOW }.to_set)
    end

    def size = numbers.size
  end

  # Records changes of issues in projects: [[project id, issue id], ...].
  def self.record(pairs)
    pairs = pairs.uniq.reject { |project_id, issue_id| project_id.nil? || issue_id.nil? }
    return if pairs.empty?

    now = Time.current
    insert_all(pairs.map { |project_id, issue_id| { project_id: project_id, issue_id: issue_id, created_at: now } })
    prune(now)
  end

  # Removes the changes older than KEEP, at most once per PRUNE_EVERY in this
  # process: one indexed delete instead of one now and then by chance.
  def self.prune(now)
    return if @pruned_at && @pruned_at > now - PRUNE_EVERY

    @pruned_at = now
    where(created_at: ...(now - KEEP)).delete_all
  end
  private_class_method :prune

  # The latest number of these projects.
  def self.latest(projects) = uncached { where(project_id: projects).maximum(:id) } || 0

  # Where the log of these projects is now.
  def self.position(projects)
    Position.of(entries(latest(projects), projects).keys)
  end

  # Whether the log of these projects is still at a position (Position#number and #size).
  def self.at?(number, size, projects)
    uncached { window(number, projects).pick(Arel.sql('MAX(id)'), Arel.sql('COUNT(*)')) } == [(number if size.positive?), size]
  end

  # The issues changed in these projects since a position, and the position now.
  def self.since(position, projects)
    entries = entries(position.number, projects)
    [entries.except(*position.numbers).values.uniq, Position.of(entries.keys)]
  end

  # { number => issue }
  def self.entries(number, projects)
    uncached { window(number, projects).pluck(:id, :issue_id) }.to_h
  end

  def self.window(number, projects)
    where(project_id: projects).where(id: (number - WINDOW + 1)..)
  end
  private_class_method :entries, :window
end
