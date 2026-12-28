# frozen_string_literal: true

# An issue as a board keeps it in memory: a task, a PI-Feature or the other end of a dependency. Plain values, read
# once with Redmine's own methods and with what the issue's fields mean on the board (PiBoardSnapshot). It answers to
# the names of the issue it was read from, so the board's calculations work with both. It never changes: a changed
# issue is read again and gets a new card. place: what it is on the board (PiBoardSnapshot#place_of).
PiBoardCard = Data.define(:id, :place, :version, :lock_version, :subject, :parent_id, :project, :status, :closed, :priority, :assigned_to_id,
                          :assigned_to, :tags, :pi_name, :iteration, :version_name, :team, :estimate, :remaining, :work_order, :may_overlap,
                          :feature_priority, :feature_estimate) do
  alias_method :closed?, :closed

  def to_param = id.to_s
  def status_id = status.id
  def project_id = project.id
  # A key of a hash by its number: the values of the card would all be hashed otherwise.
  def hash = id.hash
end
