# The dependencies of the cards on a board and the ones the plan violates. A
# dependency is a Redmine relation of the configured type ("precedes" or
# "blocks"): the issue it starts from is the predecessor, the other one depends
# on it. Other relations are no dependencies; in particular a follow-up task
# linked as a duplicate of its original is never flagged.
class PiBoardDependencies
  Dependency = Data.define(:relation, :predecessor, :dependent)

  # The dependency relations that start or end at one of the issues.
  def self.relations(settings, issue_ids)
    relations = IssueRelation.where(relation_type: settings.dependency_relation_type)
    relations.where(issue_from_id: issue_ids).or(relations.where(issue_to_id: issue_ids))
  end

  # tasks: the cards. The other end of a dependency may be any issue the user
  # may see; dependencies on issues the user may not see are left out.
  def initialize(context, tasks, user = User.current)
    @context = context
    @tasks = tasks
    @user = user
  end

  def all
    @all ||= relations.filter_map do |relation|
      predecessor = issues[relation.issue_from_id]
      dependent = issues[relation.issue_to_id]
      Dependency.new(relation: relation, predecessor: predecessor, dependent: dependent) if predecessor && dependent
    end
  end

  # The dependencies the plan violates: the dependent task is planned in the
  # same iteration as its predecessor or in an earlier one. A task without an
  # iteration is in no conflict.
  def conflicts
    @conflicts ||= all.select { |dependency| conflict?(dependency) }
  end

  # The conflicts a card is part of, as predecessor or as dependent task.
  def conflicts_of(task)
    conflicts_by_issue.fetch(task.id, [])
  end

  private

  def conflict?(dependency)
    before = position(dependency.predecessor)
    after = position(dependency.dependent)
    before && after && after <= before
  end

  # Where an issue's iteration comes in the order of all iterations, or nil.
  def position(issue)
    iteration = @context.iteration_of(issue)
    iteration && iteration_positions[iteration.id]
  end

  def iteration_positions
    @iteration_positions ||= @context.pis.flat_map(&:iterations).each_with_index.to_h { |iteration, i| [iteration.id, i] }
  end

  def conflicts_by_issue
    @conflicts_by_issue ||= conflicts.each_with_object({}) do |conflict, by_issue|
      (by_issue[conflict.predecessor.id] ||= []) << conflict
      (by_issue[conflict.dependent.id] ||= []) << conflict
    end
  end

  def relations
    @relations ||= self.class.relations(@context.settings, @tasks.map(&:id)).order(:id).to_a
  end

  # The issues at the ends of the dependencies: the cards themselves and, as
  # far as the user may see them, the issues that are no cards.
  def issues
    @issues ||= begin
      cards = @tasks.index_by(&:id)
      other_ids = relations.flat_map { |relation| [relation.issue_from_id, relation.issue_to_id] }.uniq - cards.keys
      others = Issue.visible(@user).where(id: other_ids).preload(:status, custom_values: :custom_field)
      cards.merge(others.index_by(&:id))
    end
  end
end
