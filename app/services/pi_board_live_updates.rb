# frozen_string_literal: true

# Tells the open boards that the plan changed (PB-907): after a change to an
# issue or a relation is committed, made on the board or anywhere else in
# Redmine, every project whose board can show it gets a "changed" message. The
# boards then refresh as they do when polling. Nothing is sent while live updates
# are off, and a failure never affects the change itself.
class PiBoardLiveUpdates
  MESSAGE = { changed: true }.freeze

  # project_ids: the projects of the changed issues (PiBoardChangeHooks); a board
  # shows the issues of its project and its subprojects.
  def self.projects_changed(project_ids)
    return unless PiBoardSettings.current.live_updates?

    PiBoardScope.boards_for(project_ids).each { |project| PiBoardCable.server.broadcast(PiBoardChannel.stream(project), MESSAGE) }
  rescue StandardError => e
    Rails.logger.warn("PI board live update not sent: #{e.class}: #{e.message}")
  end
end
