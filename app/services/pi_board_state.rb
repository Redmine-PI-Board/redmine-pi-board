# frozen_string_literal: true

# The board's state, updated by changes. Instead of building a board's
# data anew after every change, each Redmine process keeps the last state of
# each board view (one per user's permissions, language and view) in memory
# (PiBoardStateStore), numbered with the change log (PiBoardChange). A refresh
# applies the changes since that number: only the parts a change affects are
# built again, from the complete lanes, cells and dependency partners they
# depend on, and merged into the state. A board then gets the parts that differ
# from those it shows, whichever process answered it before.
#
# Redmine stays the only place of the plan, and issues also change outside the
# board, sometimes without callbacks. So the state is rebuilt whenever it cannot
# be sure: when the logged changes do not explain every card that changed, when
# anything but cards and dependencies changed (iterations, lanes, features,
# capacities, absences), when the lanes would change, when a change affects
# much of the board, before the PI starts (the PI backlog then lists the
# previous PI's tasks) and at least every REBUILD_AFTER.
#
# Every part is built for the state's own user, with their permissions; the
# change log only says which issue changed and never reaches the browser. The
# data is kept as the named parts the browser gets (PiBoardParts).
# This class decides between keeping, updating and rebuilding a state. Where a
# state is kept is PiBoardStateKey's, updating it PiBoardStateUpdate's and
# PiBoardStateMerge's, and the data itself is built by PiBoardData, a fresh one
# for each build, so what it keeps for one grid never reaches another. Full
# builds and updates are instrumented as "build.pi_board" and "update.pi_board"
# (ActiveSupport::Notifications).
class PiBoardState
  REBUILD_AFTER = 5.minutes
  # More changes than this at once are cheaper to rebuild.
  MAX_CHANGES = 200
  # After a state was brought to logged changes, how long its check of what the
  # log does not record (PiBoardGrid#stamp_parts: capacities, absences,
  # iterations, ...) also answers the other refreshes of the same board view.
  # With live updates every open board refreshes within two seconds of a
  # change; one check instead of one each keeps them from queueing on the
  # server. Later refreshes check for themselves, and so does every page that
  # is opened: whoever saved a capacity and opens the board must see it.
  CHECK_SHARED_FOR = 2.seconds

  # The state of a board view for a request, with the paths below its sub-path.
  def self.for(view, script_name)
    new(view, PiBoardUrls.new(script_name))
  end

  # view: the PiBoardView. urls: the paths of the data (PiBoardUrls).
  def initialize(view, urls)
    @view = view
    @urls = urls
    @caching = PiBoardCache.enabled?
    @grid = view.grid
  end

  # The parts of the board as it is now (PiBoardParts). own_check: never take
  # another request's check of what the change log does not record
  # (CHECK_SHARED_FOR).
  def parts(own_check: false) = current(own_check)[:parts]

  private

  # The current state of this board view: { version:, data:, parts:, ... }.
  def current(own_check)
    return build_state unless @caching

    state = PiBoardStateStore.read(key)
    # Most checks find nothing new: they need no lock, so they never wait (with
    # a database connection) behind another request's update.
    return state if state && unchanged?(state, own_check)

    PiBoardStateStore.locked(key) do
      state = PiBoardStateStore.read(key)
      # Another refresh of this view may have brought it up to date meanwhile.
      next state if state && unchanged?(state, own_check)

      updated = update(state)
      PiBoardStateStore.write(key, updated)
      # Brought to logged changes: the other boards are about to refresh as well.
      PiBoardStateStore.checked(key, updated[:version]) if state && updated[:version] != state[:version]
      updated
    end
  end

  # Where the state of this view is kept (PiBoardStateStore).
  def key
    @key ||= PiBoardStateKey.new(@view, @urls).to_s
  end

  def unchanged?(state, own_check)
    fresh?(state) && !PiBoardChange.after(state[:version], projects).exists? && checks_unchanged?(state, own_check)
  end

  # Whether what the change log does not record is as in the state: checked by
  # this request or, unless it wants its own check, by the request that brought
  # this state to logged changes within CHECK_SHARED_FOR.
  def checks_unchanged?(state, own_check)
    shared = !own_check && PiBoardStateStore.checked_after?(key, state[:version], CHECK_SHARED_FOR.ago)
    shared || @grid.stamp_parts == state[:checks]
  end

  def fresh?(state)
    state[:built_at] >= REBUILD_AFTER.ago
  end

  # The state brought up to date, as #unchanged? found it behind: updated by
  # the logged changes, or built again. Before the PI starts, the PI backlog
  # lists the previous PI's tasks, which an update by changes does not handle.
  def update(state)
    return build_state if state.nil? || !fresh?(state) || @grid.expected_spillovers?

    logged = PiBoardChange.after(state[:version], projects).pluck(:id, :issue_id).to_h
    ids = logged.values.uniq
    checks = @grid.stamp_parts
    return build_state if ids.empty? || ids.size > MAX_CHANGES || checks[:rest] != state[:checks][:rest]

    updated = PiBoardStateUpdate.new(@view, @urls, state).apply(ids, logged.keys.max, checks)
    return with_parts(updated) if updated

    # A card may have changed after the update read it. Rails repeats the answers of a request's
    # earlier queries, so the build would show the card as it was before.
    ActiveRecord::Base.clear_query_caches_for_current_thread
    build_state
  end

  # A full build at the latest change and with the checks, both taken before
  # the data: a change made meanwhile is applied once more by the next update,
  # or noticed by its checks, which does no harm.
  def build_state
    version = PiBoardChange.latest
    checks = @grid.stamp_parts
    versions = @grid.versions
    build = ActiveSupport::Notifications.instrument('build.pi_board', project: @view.project.id) { PiBoardData.new(@view, @urls).build }
    with_parts(build.merge(version: version, checks: checks, versions: versions, built_at: Time.current))
  end

  def with_parts(state) = state.merge(parts: PiBoardParts.of(state[:data]))

  def projects
    @projects ||= @grid.scope.projects.ids
  end
end
