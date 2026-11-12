# The dependencies between the tasks of a board (PB-601), read from the Redmine
# relations of the configured type. Everything is loaded at once for all given
# tasks, so a board with many cards needs no query per card. Only issues the
# user may see are listed.
class PiBoardDependencies
  Link = Data.define(:relation, :issue)

  # What a change of a dependency alters, for the board's change detection: a
  # relation created or removed in Redmine does not touch the tasks themselves.
  def self.stamp_part(settings, task_ids)
    IssueRelation.where(relation_type: settings.dependency_relation_type)
                 .where('issue_from_id IN (:ids) OR issue_to_id IN (:ids)', ids: task_ids)
                 .order(:id).pluck(:id, :issue_from_id, :issue_to_id)
  end

  def initialize(settings, task_ids, user = User.current)
    @settings = settings
    @task_ids = task_ids.to_set
    @user = user
  end

  # The tasks that must come before the task, and those that come after it, by
  # issue number.
  def predecessors(task) = lists[:predecessors].fetch(task.id, [])
  def successors(task) = lists[:successors].fetch(task.id, [])

  def counts(task)
    { predecessors: predecessors(task).size, successors: successors(task).size }
  end

  private

  def lists
    @lists ||= build_lists
  end

  # "A precedes B" and "A blocks B" both say: A is a predecessor of B.
  def build_lists
    lists = { predecessors: {}, successors: {} }
    visible = visible_ids
    relations.each do |relation|
      from = relation.issue_from
      to = relation.issue_to
      next unless visible.include?(from.id) && visible.include?(to.id)

      (lists[:successors][from.id] ||= []) << Link.new(relation, to) if @task_ids.include?(from.id)
      (lists[:predecessors][to.id] ||= []) << Link.new(relation, from) if @task_ids.include?(to.id)
    end
    lists.each_value { |by_task| by_task.each_value { |links| links.sort_by! { |link| link.issue.id } } }
  end

  def relations
    @relations ||= IssueRelation.where(relation_type: @settings.dependency_relation_type)
                                .where('issue_from_id IN (:ids) OR issue_to_id IN (:ids)', ids: @task_ids.to_a)
                                .preload(issue_from: :status, issue_to: :status).order(:id).to_a
  end

  def visible_ids
    ids = relations.flat_map { |relation| [relation.issue_from_id, relation.issue_to_id] }.uniq
    Issue.visible(@user).where(id: ids).pluck(:id).to_set
  end
end
