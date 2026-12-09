# frozen_string_literal: true

# One committed change to an issue (or to a relation, recorded once for each of
# its issues) of a project, numbered in order, with the time it was made. The
# boards of the project and its parents read the changes since the version they show and
# update only what those issues affect (PiBoardState). It records no
# content, only which issue changed: what a user sees of it is read again with
# their permissions. Changes Redmine makes without callbacks are not recorded;
# the board's stamp catches them.
class PiBoardChange < ApplicationRecord
  # Changes older than this are removed: a board that is further behind is
  # rebuilt anyway.
  KEEP = 1.day
  # How often a process removes the old changes.
  PRUNE_EVERY = 1.hour

  # Records changes of issues in projects: [[project id, issue id], ...], with
  # the time they were made (PiBoardChangeHooks), which is before their commit.
  # Never with a later time, such as now: a state read in between would count
  # as read before the change. Without the time the table refuses the change,
  # and the board's stamp catches it.
  def self.record(pairs, made_at)
    pairs = pairs.uniq.reject { |project_id, issue_id| project_id.nil? || issue_id.nil? }
    return if pairs.empty?

    insert_all(pairs.map { |project_id, issue_id| { project_id: project_id, issue_id: issue_id, created_at: made_at } })
    prune(Time.current)
  end

  # Removes the changes older than KEEP, at most once per PRUNE_EVERY in this
  # process: one indexed delete instead of one now and then by chance.
  def self.prune(now)
    return if @pruned_at && @pruned_at > now - PRUNE_EVERY

    @pruned_at = now
    where(created_at: ...(now - KEEP)).delete_all
  end
  private_class_method :prune

  # The number of the latest change (0 without any).
  def self.latest
    maximum(:id) || 0
  end

  # The changes in these projects after a version.
  def self.after(version, project_ids)
    where(project_id: project_ids).where(id: (version + 1)..)
  end

  # The issues changed in these projects after a version, each with the numbers
  # of its first and last change and the time the earliest of them was made, and
  # the latest version they bring the board to:
  # [{ issue id => [first, last, made at] }, version].
  def self.since(version, project_ids)
    rows = after(version, project_ids).pluck(:id, :issue_id, :created_at)
    [rows.group_by(&:second).transform_values { |changes| [*changes.map(&:first).minmax, changes.map(&:last).min] },
     rows.map(&:first).max || version]
  end
end
