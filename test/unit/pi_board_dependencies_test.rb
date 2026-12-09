# frozen_string_literal: true

require_relative '../test_helper'

# The dependencies of the cards and how the plan orders them.
class PiBoardDependenciesTest < ActiveSupport::TestCase
  def setup
    @project = Project.find(1)
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    @next = Version.create!(project: @project, name: '2026-PI5-I1', effective_date: '2027-01-10')
    @values = { 'tracker_roles' => { '1' => 'task', '2' => 'feature' } }
    @tasks = []
    User.current = User.find(1)
  end

  def task(version, **attrs)
    @tasks << Issue.generate!(project: @project, tracker_id: 1, fixed_version: version, **attrs)
    @tasks.last
  end

  def relate(from, to, type = 'precedes')
    IssueRelation.create!(issue_from: from, issue_to: to, relation_type: type)
  end

  def dependencies(tasks = @tasks)
    PiBoardDependencies.new(PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(@values)), tasks)
  end

  def test_dependent_task_in_a_later_iteration_is_fine
    relation = relate(task(@i1), task(@i2))

    deps = dependencies
    assert_equal [relation], deps.all.map(&:relation)
    dependency, = deps.all
    assert_equal [@tasks.first, @tasks.last], [dependency.predecessor, dependency.dependent]
    assert_equal :fine, deps.order_of(dependency)
  end

  def test_dependent_task_in_the_same_or_an_earlier_iteration_is_out_of_order
    same = relate(task(@i1), task(@i1))
    earlier = relate(task(@next), task(@i2)) # the predecessor is planned in the next PI

    deps = dependencies
    assert_equal [same, earlier], deps.all.map(&:relation)
    assert_equal [:same, :wrong], deps.all.map { |dependency| deps.order_of(dependency) }
  end

  def test_follows_is_the_same_dependency_seen_from_the_other_end
    predecessor = task(@i2)
    dependent = task(@i1)
    relate(dependent, predecessor, 'follows')

    dependency, = dependencies.all
    assert_equal [predecessor, dependent], [dependency.predecessor, dependency.dependent]
  end

  def test_unplanned_tasks_have_no_order
    relate(task(nil), task(@i1))
    relate(task(@i1), task(nil))

    deps = dependencies
    assert_equal [nil, nil], deps.all.map { |dependency| deps.order_of(dependency) }
  end

  def test_only_the_configured_relation_type_is_a_dependency
    relate(task(@i1), task(@i1), 'blocks')
    relate(task(@i1), task(@i1), 'duplicates')    # a follow-up of a spillover
    relate(task(@i1), task(@i1), 'relates')

    assert_empty dependencies.all

    @values['dependency_relation_type'] = 'blocks'
    assert_equal [[@tasks[0], @tasks[1]]], dependencies.all.map { |d| [d.predecessor, d.dependent] }
  end

  def test_dependencies_on_issues_that_are_no_cards_count
    card = task(@i1)
    other = Issue.generate!(project: @project, tracker_id: 1, fixed_version: @next)
    relate(other, card)

    assert_equal [other], dependencies([card]).all.map(&:predecessor)
  end

  def test_dependencies_on_issues_the_user_may_not_see_are_left_out
    card = task(@i1)
    with_settings cross_project_issue_relations: '1' do
      relate(Issue.generate!(project: Project.find(2), tracker_id: 1), card)    # private project
    end

    with_current_user User.find(3) do
      assert_empty dependencies([card]).all
    end
    assert_equal 1, dependencies([card]).all.size
  end
end
