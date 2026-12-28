# frozen_string_literal: true

# Whether a board's snapshot (PiBoardSnapshot) still is what Redmine has, also after a change the change log does not
# know: Redmine changes some issues without callbacks, and iterations, people, capacities and names are not in the
# log. Read without loading a card.
class PiBoardChecks
  # grid: of a context read for this check, not the one a snapshot keeps.
  def initialize(grid)
    @grid = grid
    @context = grid.context
    @scope = grid.scope
  end

  # The issues that differ from the snapshot's; nil if anything else does. rest: what #rest was for the snapshot.
  def changed_since(snapshot, rest)
    return if self.rest != rest

    before = snapshot.versions
    ends = differing(before[:relations], relations).flat_map { |id| (before[:relations][id] || []) | (relations[id] || []) }
    differing(before[:issues], issues(snapshot.features.keys)) | ends
  end

  # A digest of everything on the board that is no issue and no dependency.
  def rest
    @rest ||= Digest::SHA256.hexdigest([*names, *planning].to_json)
  end

  private

  def tasks = @tasks ||= versions_of(@grid.candidate_tasks)

  def relations
    @relations ||= PiBoardDependencies.relations(@context.settings, tasks.keys)
                                      .pluck(:id, :issue_from_id, :issue_to_id).to_h { |id, *ends| [id, ends] }
  end

  # The keys whose values differ between two hashes.
  def differing(before, now)
    before == now ? [] : (before.keys | now.keys).reject { |key| before[key] == now[key] }
  end

  # The versions of what a snapshot with these PI-Features holds: the tasks that can be cards, the PI-Features and
  # their other tasks, and the other ends of the dependencies. A change of one in another project is logged only for
  # the boards of that project (PiBoardChangeHooks).
  def issues(features)
    tasks.merge(versions_of(PiBoardFeatures.planned_for(@context, @grid.pi, @scope)), versions_of(@scope.features.where(id: features)),
                versions_of(@scope.tasks.where(parent_id: features).where.not(id: tasks.keys)),
                versions_of(Issue.visible(@scope.user).where(id: relations.values.flatten.uniq - tasks.keys)))
  end

  # What changes with each save of these issues, { id => [lock version, assignee] }. The assignee too: Redmine
  # clears it in bulk, without a new lock version, when someone leaves a project.
  def versions_of(issues)
    issues.pluck(:id, :lock_version, :assigned_to_id).to_h { |id, *version| [id, version] }
  end

  # The names Redmine shows, which change without any issue changing.
  def names
    [IssueStatus.pluck(:id, :name, :is_closed), IssuePriority.pluck(:id, :name, :is_default, :position), User.maximum(:updated_on),
     @scope.projects.pluck(:id, :name)]
  end

  def planning
    [@context.configuration_errors, @grid.expected_spillovers_of,
     @context.pis.map { |pi| [pi.name, pi.iterations.map { |iteration| iteration_values(iteration) }] },
     @grid.milestones.stamp,
     @context.teams.map(&:id), [*@context.teams, nil].map { |team| [team&.id, @context.members(team).map(&:id)] },
     @grid.capacities.stamp, @context.absences.stamp]
  end

  def iteration_values(iteration)
    [iteration.id, iteration.name, iteration.locked?, iteration.start_date, iteration.end_date]
  end
end
