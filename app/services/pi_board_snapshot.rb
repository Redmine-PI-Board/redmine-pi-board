# frozen_string_literal: true

# Everything a board is worked out from, as its user sees it in Redmine at one moment: the tasks that can be cards,
# the PI-Features, the dependencies with the issues at their other end and, through the context, the iterations,
# teams, people, capacities and absences. It is read in full once. After a change only the changed issues are read
# again (#with), and everything the board shows is worked out anew from it (PiBoardData), without a query. So a
# board is worked out in one way, whether it is new or changed.
class PiBoardSnapshot
  # A dependency (IssueRelation) without its record.
  Relation = Data.define(:id, :issue_from_id, :issue_to_id)

  # tasks: those that can be cards, by issue number. features: the PI-Features of the PI and those above the tasks.
  # relations: Relation by number. parents: the numbers of the PI-Features, also of those the user may not see.
  # childless: the open PI-Features of the PI without any task. beyond_roles: what the roles in the board's projects do
  # not decide on, so that people who have the same may see different things: private issues as [:issue, number], and
  # the other projects that something on the board comes from as [:project, number].
  attr_reader :context, :pi, :capacities, :milestones, :tasks, :features, :relations, :parents, :childless, :beyond_roles

  # context: what does not depend on the issues; it is kept as long as the snapshot. scope: the issues the user sees.
  def initialize(context, pi, scope)
    @context = context
    @pi = pi
    @scope = scope
    @capacities = PiBoardCapacities.new(context, pi)
    @milestones = PiBoardMilestones.new(context, pi)
    @board_projects = scope.projects.ids.to_set
    @issues = @features = @relations = {} # @issues: every issue read, nil for one the user may not see
    @parents = Set.new
    @beyond_roles = beyond_roles_among(private_issues_and_absences) | shared_versions
    read(grid.candidate_tasks)
    read(PiBoardFeatures.planned_for(context, pi, scope))
    complete(@issues.keys)
  end

  # The snapshot after these issues changed; nil if one of them is an absence, as it is part of what is kept.
  # scope: of the user who asks now, with the same rights as the one it was read for (PiBoardStateKey).
  def with(ids, scope)
    copy = dup
    copy if copy.read_again(ids, scope)
  end

  # Whether a PI-Feature is planned for the PI; the others only have tasks on its board.
  def planned?(feature_id) = @features[feature_id]&.pi_name == @pi.name

  # Every task of a PI-Feature that the user may see, by issue number.
  def tasks_of(feature_id)
    @below ||= (@tasks.values + @elsewhere.values).group_by(&:parent_id)
    @below.fetch(feature_id, []).sort_by(&:id)
  end

  # An issue of the board or the other end of a dependency, nil if the user may not see it.
  def card(id) = @issues[id]

  # The versions of the issues and the dependencies it was read from, to compare with Redmine (PiBoardChecks).
  def versions
    cards = @tasks.merge(@features, @elsewhere, @issues.slice(*ends).compact)
    { issues: cards.transform_values { |card| [card.lock_version, card.assigned_to_id] },
      relations: @relations.transform_values { |relation| [relation.issue_from_id, relation.issue_to_id] } }
  end

  protected

  # Each changed issue is read once, whatever it is. False if one of them is or was an absence.
  def read_again(ids, scope)
    @scope = scope
    @issues = @issues.except(*ids)
    @parents -= ids
    changed = read(Issue.where(id: ids))
    return false if ids.any? { |id| @context.absences.find(id) }
    return false if changed.any? { |issue| settings.absence_tracker_ids.include?(issue.tracker_id) }

    complete(ids)
    true
  end

  private

  def settings = @context.settings
  def grid = PiBoardGrid.new(@context, @pi, @scope)

  # Sorts the issues by what they are on the board, after these were read, and reads what belongs to them and is not
  # known yet: the PI-Features above the tasks, the other tasks below the PI-Features, and the dependencies with the
  # issues at their other end. An issue that does not belong to the board any more is forgotten: nothing would tell of
  # its next change.
  def complete(ids)
    @tasks = at(:card)
    above = @tasks.values.filter_map(&:parent_id).to_set
    learn(above)
    known = @features.keys
    @features = at(:feature).select { |id, feature| feature.pi_name == @pi.name || above.include?(id) }
    read_other_tasks_of(@features.keys - known)
    @elsewhere = at(:task).select { |_, task| @features.key?(task.parent_id) }
    @below = nil
    @relations = relations_after(ids)
    learn(ends)
    @issues = @issues.slice(*@tasks.keys, *@features.keys, *@elsewhere.keys, *above, *ends)
    @childless = read_childless
  end

  def at(place) = @issues.select { |_, card| card&.place == place }

  # Reads those of these issues that are not known yet.
  def learn(ids)
    unknown = ids.reject { |id| @issues.key?(id) }
    return if unknown.empty?

    @issues = @issues.merge(unknown.index_with(nil))
    read(Issue.where(id: unknown))
  end

  # The tasks of these PI-Features that are no cards here: done, or in another PI.
  def read_other_tasks_of(features)
    read(@scope.tasks.where(parent_id: features).where.not(id: @tasks.keys)) if features.any?
  end

  # Reads issues with their version: as cards those the user may see.
  def read(issues)
    loaded = PiBoardVersion.with(issues).to_a
    share_records(loaded)
    @context.preload_custom_values(loaded)
    tags = PiBoardTags.new(loaded, @scope.user)
    @issues = @issues.merge(loaded.to_h { |issue| [issue.id, (card_of(issue, tags.of(issue)) if issue.visible?(@scope.user))] })
    @parents |= loaded.filter_map { |issue| issue.id if feature?(issue) }
    @beyond_roles |= beyond_roles_among(loaded)
    loaded
  end

  # Gives the issues the records that many of them share; each is read once for the snapshot.
  def share_records(issues)
    @shared ||= Hash.new { |shared, name| shared[name] = {} }
    { project: Project, status: IssueStatus, priority: IssuePriority, assigned_to: Principal, fixed_version: Version }.each do |name, model|
      key = Issue.reflect_on_association(name).foreign_key
      missing = issues.filter_map { |issue| issue[key] }.uniq - @shared[name].keys
      model.where(id: missing).each { |record| @shared[name][record.id] = record } if missing.any?
      issues.each { |issue| issue.association(name).target = @shared[name][issue[key]] }
    end
  end

  def card_of(issue, tags)
    PiBoardCard.new(id: issue.id, place: place_of(issue), version: PiBoardVersion.of(issue), lock_version: issue.lock_version,
                    subject: issue.subject, parent_id: issue.parent_id, project: issue.project, status: issue.status,
                    closed: issue.closed?, priority: issue.priority, assigned_to_id: issue.assigned_to_id,
                    assigned_to: issue.assigned_to, tags: tags, pi_name: @context.pi_of(issue),
                    iteration: @context.iteration_of(issue), version_name: issue.fixed_version&.name,
                    team: @context.team_for(issue), estimate: @context.estimate_of(issue),
                    remaining: @context.remaining_estimate_of(issue), work_order: @context.work_order_key(issue),
                    may_overlap: @context.may_overlap?(issue), feature_priority: @context.feature_priority_of(issue),
                    feature_estimate: @context.feature_estimate_of(issue))
  end

  # What an issue is on the board: a task that can be a card, another task (done, or in another PI) or a PI-Feature;
  # nil for any other issue, and for those of other projects.
  def place_of(issue)
    return unless @board_projects.include?(issue.project_id)
    return :feature if feature?(issue)
    return unless settings.task_tracker_ids.include?(issue.tracker_id)

    grid.candidate?(issue) ? :card : :task
  end

  def feature?(issue) = settings.feature_tracker_ids.include?(issue.tracker_id)

  # The dependencies of the tasks, those of these issues read again.
  def relations_after(ids)
    read = PiBoardDependencies.relations(settings, ids).pluck(:id, :issue_from_id, :issue_to_id)
                              .to_h { |id, from, to| [id, Relation.new(id, from, to)] }
    others = @relations.reject { |_, relation| ids.include?(relation.issue_from_id) || ids.include?(relation.issue_to_id) }
    others.merge(read).select { |_, relation| @tasks.key?(relation.issue_from_id) || @tasks.key?(relation.issue_to_id) }
  end

  def ends = @relations.values.flat_map { |relation| [relation.issue_from_id, relation.issue_to_id] }.uniq

  # A task counts wherever it is: done, in another PI or hidden from the user.
  def read_childless
    parents = @tasks.values.to_set(&:parent_id)
    open = @features.values.reject(&:closed).map(&:id).select { |id| planned?(id) && parents.exclude?(id) }
    open.empty? ? open : open - Issue.where(parent_id: open, tracker_id: settings.task_tracker_ids).distinct.pluck(:parent_id)
  end

  # The #beyond_roles of issues, read without the user's rights: it is about the others.
  def beyond_roles_among(issues)
    issues.pluck(:id, :project_id, :is_private)
          .flat_map { |id, project, secret| [([:issue, id] if secret), *other_project(project)] }.compact.to_set
  end

  # Of the board's projects, and the absences of its people, also those the user may not see.
  def private_issues_and_absences
    trackers = settings.absence_tracker_ids
    absences = trackers.empty? ? Issue.none : Issue.where(tracker_id: trackers, assigned_to_id: @context.people.map(&:id))
    Issue.where(project_id: @board_projects.to_a, is_private: true).or(Issue.where(id: absences))
  end

  # The other projects whose versions are releases on the board, or start on a date that only some of their roles see.
  def shared_versions
    return Set.new unless settings.release_type_field || settings.hidden_fields.key?(:iteration_start_field)

    @context.project.shared_versions.pluck(:project_id).uniq.flat_map { |project| other_project(project) }.to_set
  end

  def other_project(id) = @board_projects.include?(id) ? [] : [[:project, id]]
end
