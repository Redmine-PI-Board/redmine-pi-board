# frozen_string_literal: true

# One committed change to an issue (or to a relation, recorded once for each of
# its issues) of a project, numbered in order. The boards of the project and its
# parents learn from it, with one cheap query, that something changed since their
# state was built (PiBoardState). It records no content, only which issue
# changed: what a user sees of it is read again with their permissions. Changes
# Redmine makes without callbacks are not recorded; the checks of the state
# (PiBoardGrid#stamp_parts) find them.
class PiBoardChange < ApplicationRecord
  # Changes older than this are removed: a board that is further behind is
  # rebuilt anyway.
  KEEP = 1.day
  # How often a process removes the old changes.
  PRUNE_EVERY = 1.hour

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

  # The number of the latest change (0 without any).
  def self.latest
    maximum(:id) || 0
  end

  # The changes in these projects after a version.
  def self.after(version, project_ids)
    where(project_id: project_ids).where(id: (version + 1)..)
  end
end
