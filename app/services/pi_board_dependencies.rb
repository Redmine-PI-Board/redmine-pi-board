# frozen_string_literal: true

# The dependencies of the cards on a board and the ones the plan violates. A
# dependency is a Redmine relation of the configured type ("precedes" or
# "blocks"): the issue it starts from is the predecessor, the other one depends
# on it. Other relations are no dependencies; in particular a follow-up task
# linked as a duplicate of its original is never flagged. Everything is loaded
# at once for all cards, so a board with many cards needs no query per card.
class PiBoardDependencies
  Dependency = Data.define(:relation, :predecessor, :dependent)
  # One end of a dependency seen from a card: the relation and the other issue.
  Link = Data.define(:relation, :issue)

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

  # The issues that must come before the task, and those that come after it,
  # by issue number (PB-601).
  def predecessors(task) = links[:predecessors].fetch(task.id, [])
  def successors(task) = links[:successors].fetch(task.id, [])

  def counts(task)
    { predecessors: predecessors(task).size, successors: successors(task).size }
  end

  # The dependencies the plan violates: the dependent task is planned in the
  # same iteration as its predecessor or in an earlier one. A task without an
  # iteration is in no conflict.
  def conflicts
    @conflicts ||= all.select { |dependency| conflict?(dependency) }
  end

  # How the plan orders a dependency by iteration, over all PIs: :fine if the
  # predecessor is planned in an earlier iteration, :same if both are in the
  # same one, :wrong if the dependent task is planned earlier, nil if one of
  # them has no iteration. PiBoardDependencyLevels turns this into a level.
  def order_of(dependency)
    before = position(dependency.predecessor)
    after = position(dependency.dependent)
    return unless before && after

    (after <=> before).then { |sign| { 1 => :fine, 0 => :same, -1 => :wrong }[sign] }
  end

  # The conflicts a card is part of, as predecessor or as dependent task.
  def conflicts_of(task)
    conflicts_by_issue.fetch(task.id, [])
  end

  private

  def links
    @links ||= begin
      links = all.each_with_object(predecessors: {}, successors: {}) do |dependency, by_direction|
        (by_direction[:successors][dependency.predecessor.id] ||= []) << Link.new(dependency.relation, dependency.dependent)
        (by_direction[:predecessors][dependency.dependent.id] ||= []) << Link.new(dependency.relation, dependency.predecessor)
      end
      links.each_value { |by_issue| by_issue.each_value { |list| list.sort_by! { |link| link.issue.id } } }
    end
  end

  def conflict?(dependency)
    [:same, :wrong].include?(order_of(dependency))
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
