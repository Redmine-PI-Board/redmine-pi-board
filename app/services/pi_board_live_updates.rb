# Tells the open boards that the plan changed (PB-907): after a change to an
# issue or a relation is committed, made on the board or anywhere else in
# Redmine, every project whose board can show it gets a "changed" message. The
# boards then refresh as they do when polling. Nothing is sent while live updates
# are off, and a failure never affects the change itself.
class PiBoardLiveUpdates
  MESSAGE = { changed: true }.freeze

  # The issue's project and, after a move, its previous one, with their parents:
  # a board shows the issues of its project and its subprojects.
  def self.issue_changed(issue)
    projects_changed([issue.project_id, issue.project_id_previously_was])
  end

  def self.relation_changed(relation)
    projects_changed(Issue.where(id: [relation.issue_from_id, relation.issue_to_id]).distinct.pluck(:project_id))
  end

  def self.projects_changed(project_ids)
    return unless PiBoardSettings.current.live_updates?

    boards(project_ids.compact.uniq).each { |project| PiBoardCable.server.broadcast(PiBoardChannel.stream(project), MESSAGE) }
  rescue StandardError => e
    Rails.logger.warn("PI board live update not sent: #{e.class}: #{e.message}")
  end

  def self.boards(project_ids)
    projects = Project.where(id: project_ids).to_a
    return [] if projects.empty?

    ids = projects.flat_map { |project| project.self_and_ancestors.pluck(:id) }.uniq
    Project.where(id: ids).has_module(:program_board).to_a
  end
end
