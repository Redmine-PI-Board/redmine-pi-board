# frozen_string_literal: true

# The state of a board view in this Redmine process: a snapshot of what the board shows (PiBoardSnapshot) and the
# parts made of it for the browser (PiBoardParts). A refresh reads the issues again that changed since, and works the
# board out anew from the snapshot: all of it, because that takes a few hundredths of a second and needs no rules
# about what a change affects.
#
# Redmine stays the only place of the plan. A refresh that finds a new entry in the change log (PiBoardChange), or
# comes CHECK_AFTER the last comparison, compares the state with Redmine (PiBoardChecks): Redmine also changes issues
# without telling the log, and iterations, people and capacities are not in it. The state is read in full when
# anything but issues changed and at least every REBUILD_AFTER.
#
# People with the same permissions, language and view share a state (PiBoardStateKey): it is made with the rights of
# the one who asks. Full builds and updates are instrumented as "build.pi_board" and "update.pi_board"
# (ActiveSupport::Notifications).
class PiBoardState
  REBUILD_AFTER = 5.minutes
  # With live updates every open board asks within two seconds of a change: one comparison answers them all.
  CHECK_AFTER = 2.seconds

  # version: the number of the last change in the log it knows. rest: PiBoardChecks#rest. kept: PiBoardKept.
  State = Data.define(:snapshot, :parts, :kept, :version, :rest, :checked_at, :built_at)

  # The state of a board view for a request, with the paths below its sub-path. since: when it must have been
  # compared with Redmine; whoever opens the page wants to see the capacity just saved.
  def self.for(view, script_name, since: CHECK_AFTER.ago)
    new(view, PiBoardUrls.new(script_name), since)
  end

  def initialize(view, urls, since)
    @view = view
    @urls = urls
    @since = since
  end

  # The parts (PiBoardParts) of the board as it is now.
  def parts = current.parts

  private

  # Everything is read past Rails' query cache: it keeps the answers of a request, also after another one changed
  # something.
  def current
    return ActiveRecord::Base.uncached { build } unless PiBoardCache.enabled?

    key = PiBoardStateKey.new(@view, @urls).to_s
    state = PiBoardStateStore.read(key)
    # Most find it current: they never wait behind another request's update.
    return state if current?(state)

    PiBoardStateStore.locked(key) do
      state = PiBoardStateStore.read(key)
      next state if current?(state) # another request did it meanwhile

      ActiveRecord::Base.uncached { update(state) || build }.tap { |updated| PiBoardStateStore.write(key, updated) }
    end
  end

  def current?(state)
    state && state.checked_at >= @since && state.built_at >= REBUILD_AFTER.ago && changes_since(state.version).none?
  end

  # The state after the changes since it was made; nil if it must be built.
  def update(state)
    return if state.nil? || state.built_at < REBUILD_AFTER.ago

    # The time and the log first: a change made while the rest is read is found by the next refresh.
    now = Time.current
    logged = changes_since(state.version).pluck(:id, :issue_id).to_h
    found = PiBoardChecks.new(@view.grid).changed_since(state.snapshot, state.rest)
    return if found.nil?

    state = state.with(version: logged.keys.max || state.version, checked_at: now)
    changed = logged.values | found
    return state if changed.empty?

    ActiveSupport::Notifications.instrument('update.pi_board', project: @view.project.id, changes: changed.size) do
      snapshot = state.snapshot.with(changed, @view.scope)
      snapshot && state.with(**made_of(snapshot, state.kept))
    end
  end

  # A full build. The log and the checks are read before the data: a change made meanwhile is applied once more by
  # the next update, which does no harm.
  def build
    now = Time.current
    version = PiBoardChange.latest
    rest = PiBoardChecks.new(@view.grid).rest
    ActiveSupport::Notifications.instrument('build.pi_board', project: @view.project.id) do
      snapshot = PiBoardSnapshot.new(@view.context, @view.pi, @view.scope)
      State.new(version: version, rest: rest, checked_at: now, built_at: now, **made_of(snapshot, nil))
    end
  end

  # What the browser gets of a snapshot. before: what was kept of the snapshot before.
  def made_of(snapshot, before)
    kept = PiBoardKept.new(before)
    { snapshot: snapshot, kept: kept, parts: PiBoardData.new(@view.of(snapshot), @urls, kept: kept).build[:parts] }
  end

  def changes_since(version)
    @projects ||= @view.scope.projects.ids
    PiBoardChange.after(version, @projects)
  end
end
