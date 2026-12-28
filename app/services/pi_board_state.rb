# frozen_string_literal: true

# The state of a board view in this Redmine process: a snapshot of what the board shows (PiBoardSnapshot) and the
# parts made of it for the browser (PiBoardParts). A refresh reads the change log (PiBoardChange), reads the issues
# again that changed since, and works the board out anew from the snapshot: all of it, because that takes a few
# hundredths of a second and needs no rules about what a change affects.
#
# Redmine stays the only place of the plan. It also changes issues without telling the log, and iterations,
# people and capacities are not in it: every CHECK_AFTER the state is compared with Redmine (PiBoardChecks), and it
# is read in full when anything but issues changed and at least every REBUILD_AFTER.
#
# People with the same rights share a state (PiBoardStateKey): it is made with the rights of the one who asks, and
# everybody's rights are looked up for each answer. Full builds and updates are instrumented as
# "build.pi_board" and "update.pi_board" (ActiveSupport::Notifications).
class PiBoardState
  REBUILD_AFTER = 5.minutes
  CHECK_AFTER = 15.seconds

  # position: how far in the change log it is (PiBoardChange::Position). rest: PiBoardChecks#rest. kept: PiBoardKept.
  State = Data.define(:snapshot, :data, :parts, :kept, :position, :rest, :checked_at, :built_at) do
    # What a board that shows this state sends with its next check (.nothing_new?).
    def seen = "#{position.number}-#{position.size}-#{checked_at.to_i}"
  end

  # Whether a board that was answered with this (State#seen) has nothing to learn: nothing was logged since, and its
  # state was compared with Redmine not long ago. One small query, and the answer shows nobody anything.
  def self.nothing_new?(seen, project)
    number, size, checked_at = seen.to_s.split('-').map(&:to_i)
    checked_at.to_i > CHECK_AFTER.ago.to_i && PiBoardChange.at?(number, size, PiBoardScope.projects_of(project).select(:id))
  end

  # The state of a board view for a request, with the paths below its sub-path. since: when it must have been
  # compared with Redmine; whoever opens the page wants to see the capacity just saved.
  def self.for(view, script_name, since: CHECK_AFTER.ago)
    new(view, PiBoardUrls.new(script_name), since)
  end

  # Who shares the state (PiBoardStateKey), once it is worked out; nil while nothing is cached.
  attr_reader :key

  def initialize(view, urls, since)
    @view = view
    @urls = urls
    @since = since
  end

  # What a board that shows parts with these stamps gets of the board as it is now (PiBoardParts.answer).
  def answer(shown) = PiBoardParts.answer(parts, shown, current.seen)

  # The parts of the board as it is now, with what the filters of its address add.
  def parts = PiBoardFilteredParts.of(@view, current)

  # The state of the whole board as it is now, for this request.
  def current
    @current ||= PiBoardCache.enabled? ? shared : ActiveRecord::Base.uncached { build }
  end

  private

  # The state of everybody with these rights. What their roles do not decide on (PiBoardStateStore.beyond_roles) is part
  # of the key and may be found only when the board is read: then the key is worked out again.
  def shared
    @key = PiBoardStateKey.new(@view, @urls, PiBoardStateStore.beyond_roles(@view.project.id))
    state = PiBoardStateStore.read(key.to_s)
    # Most find it current: they never wait behind another request's update.
    return state if current?(state)

    state = PiBoardStateStore.locked(key.to_s) do
      PiBoardStateStore.beyond_roles(@view.project.id) == key.beyond_roles ? brought_up_to_date : :other_key
    end
    state == :other_key ? shared : state
  end

  # Everything is read past Rails' query cache: it keeps the answers of a request, also after another one changed
  # something.
  def brought_up_to_date
    state = PiBoardStateStore.read(key.to_s)
    return state if current?(state) # another request did it meanwhile

    ActiveRecord::Base.uncached { update(state) || build }.tap { |updated| keep(updated) }
  end

  def keep(state)
    beyond_roles = PiBoardStateStore.add_beyond_roles(@view.project.id, state.snapshot.beyond_roles)
    @key = PiBoardStateKey.new(@view, @urls, beyond_roles) if beyond_roles != key.beyond_roles
    PiBoardStateStore.write(key.to_s, state)
  end

  def current?(state)
    state && key.beyond_roles >= state.snapshot.beyond_roles &&
      state.checked_at >= @since && state.built_at >= REBUILD_AFTER.ago &&
      PiBoardChange.at?(state.position.number, state.position.size, projects)
  end

  # The state after the changes since it was made; nil if it must be built.
  def update(state)
    return if state.nil? || state.built_at < REBUILD_AFTER.ago

    # The log first: a change made after it was read is found by the next refresh.
    changed, position = PiBoardChange.since(state.position, projects)
    if state.checked_at < @since
      now = Time.current
      found = PiBoardChecks.new(@view.grid).changed_since(state.snapshot, state.rest)
      return if found.nil?

      changed |= found
      state = state.with(checked_at: now)
    end
    state = state.with(position: position)
    return state if changed.empty?

    ActiveSupport::Notifications.instrument('update.pi_board', project: @view.project.id, changes: changed.size) do
      snapshot = state.snapshot.with(changed, @view.scope)
      snapshot && state.with(**made_of(snapshot, state.kept))
    end
  end

  # A full build. The position in the log and the checks are read before the data: a change made meanwhile is
  # applied once more by the next update, which does no harm.
  def build
    now = Time.current
    position = PiBoardChange.position(projects)
    rest = PiBoardChecks.new(@view.grid).rest
    ActiveSupport::Notifications.instrument('build.pi_board', project: @view.project.id) do
      snapshot = PiBoardSnapshot.new(@view.context, @view.pi, @view.scope)
      State.new(position: position, rest: rest, checked_at: now, built_at: now, **made_of(snapshot, nil))
    end
  end

  # What the browser gets of a snapshot. before: what was kept of the snapshot before.
  def made_of(snapshot, before)
    kept = PiBoardKept.new(before)
    { snapshot: snapshot, kept: kept, **PiBoardData.new(@view.of(snapshot, kept: kept), @urls).build }
  end

  def projects = @projects ||= @view.scope.projects.ids
end
