# frozen_string_literal: true

# The board's state, updated by changes. Instead of building a board's
# data anew after every change, each Redmine process keeps the last state of
# each board view (one per user's permissions, language and view) in memory
# (PiBoardStateStore), numbered with the change log (PiBoardChange). A refresh
# applies the changes since that number: only the parts a change affects are
# built again, from the complete lanes, cells and dependency partners they
# depend on, and merged into the state. A board then gets only what changed
# since the version it shows.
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
# change log only says which issue changed and never reaches the browser.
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

  # The same state outside a request (PiBoardPrerenderJob), with the paths
  # below Redmine's own sub-path.
  def self.background(view)
    new(view, PiBoardUrls.new)
  end

  # What a board showing a version needs: nil if nothing changed, the changed
  # parts if the state can tell them, otherwise the whole data. A version is the
  # build it started from, the number of the last change applied and the time
  # its data was read, in microseconds, e.g. "3f2a91c04b7e-1042-1796834661000000":
  # after a rebuild (another build) the board gets it whole.
  def self.answer(state, version)
    build, number, read_at = version.to_s.split('-', 3)
    number = Integer(number, exception: false)
    return state[:data] unless build == state[:build] && number&.between?(state[:since], state[:version])
    return if number == state[:version]

    steps = state[:history].select { |step| step[:version] > number }
    read_at = Integer(read_at, exception: false)
    steps.any? { |step| between?(step, number, read_at) } ? state[:data] : delta(state, steps, read_at)
  end

  # Whether a board at this version, with data read at this time, may stand
  # between two changes of an issue that the step applied at once. It has the
  # first of them by its number, as another process answered it in between, or
  # it may have it as its data was read after that change was made (#read; a
  # version without the time counts as read now). It then shows the issue where
  # this process never saw it, and the parts of the step, from where the issue
  # was before to where it is now, would leave it there.
  def self.between?(step, number, read_at)
    step[:logged].any? do |_, (first, last, made_at)|
      first < last && number < last && (first <= number || read_at.nil? || made_at.to_r * 1_000_000 < read_at)
    end
  end
  private_class_method :between?

  # The parts that changed in these steps, as the refresh sends them to a board
  # whose data was read at this time. The board keeps the rest of its data, so
  # its version says the later of the two times: the parts never make a board
  # look as if all of it was read earlier.
  def self.delta(state, steps, read_at)
    data = state[:data]
    rows = data[:rows].index_by { |row| row[:key] }
    parts = noted(steps, :parts)
    { version: version(state, read_at),
      delta: { cards: noted(steps, :cards).index_with { |id| data[:cards][id] },
               cells: places_now(rows, noted(steps, :cells), :cells),
               loads: places_now(rows, noted(steps, :loads), :loads),
               backlog: (data[:backlog] if parts.include?(:backlog)),
               dependency_pairs: (data[:dependency_pairs] if parts.include?(:dependency_pairs)),
               panels: (data[:panels] if parts.include?(:panels)) }.compact }
  end
  private_class_method :delta

  # What these steps noted under a name, each once.
  def self.noted(steps, name)
    steps.flat_map { |step| step[name] }.uniq
  end
  private_class_method :noted

  # These places ([row key, column]) of a field of the rows (by key) as
  # [row key, column, content]; places of rows that are gone are left out.
  def self.places_now(rows, places, field)
    places.filter_map { |key, col| rows[key] && [key, col, rows[key][field][col]] }
  end
  private_class_method :places_now

  # The version of the data a state sends: its build, its number and the time it
  # was read (rounded up to microseconds, so never earlier), or the time the
  # board's own data was read (read_at) if that is later.
  def self.version(state, read_at = nil)
    [state[:build], state[:version], [read_at, (state[:read_at].to_r * 1_000_000).ceil].compact.max].join('-')
  end

  # The data of a state as JSON, escaped for HTML as well, so the page can carry
  # it in a script element; it stays valid JSON.
  def self.json(state)
    ERB::Util.json_escape(state[:data].to_json).html_safe
  end

  # view: the PiBoardView. urls: the paths of the data (PiBoardUrls).
  def initialize(view, urls)
    @view = view
    @urls = urls
    @caching = PiBoardCache.enabled?
    @grid = view.grid
  end

  # The current state of this board view: { version:, data:, ... }. own_check:
  # never take another request's check of what the change log does not record
  # (CHECK_SHARED_FOR).
  def current(own_check: false)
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

  # The data of a state compressed with gzip, made once per state and kept next
  # to it (PiBoardStateStore): every board that is behind gets it after a
  # rebuild. A large board's data is about 2 MB; compressing it for every board
  # that refreshes cost more than reading it.
  def gzip(state)
    return Zlib.gzip(self.class.json(state)) unless @caching

    PiBoardStateStore.gzip(key, state) { Zlib.gzip(self.class.json(state)) }
  end

  private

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

    logged, version = PiBoardChange.since(state[:version], projects)
    ids = logged.keys
    checks = @grid.stamp_parts
    return build_state if ids.empty? || ids.size > MAX_CHANGES || checks[:rest] != state[:checks][:rest]

    updated = PiBoardStateUpdate.new(@view, @urls, state).apply(logged, version, checks)
    unless updated
      # A card may have changed after the update read it. Rails repeats the answers of a request's
      # earlier queries, so the build would show the card as it was before.
      ActiveRecord::Base.clear_query_caches_for_current_thread
      return build_state
    end

    # The state may have shown one of these changes before it was logged
    # (#read): the update then found the card where it is now, so its parts do
    # not cover where a board of another process still shows it. Boards behind
    # this update get the whole board. Not for a PI-Feature, which is nowhere a
    # card and logged after each of its tasks (PiBoardStateMerge#state).
    early = logged.except(*state[:feature_items].keys).any? { |_, (_, _, made_at)| made_at < state[:read_at] }
    read(early ? updated.merge(since: version, history: []) : updated)
  end

  # A full build at the latest change and with the checks, both taken before
  # the data: a change made meanwhile is applied once more by the next update,
  # or noticed by its checks, which does no harm.
  def build_state
    version = PiBoardChange.latest
    checks = @grid.stamp_parts
    versions = @grid.versions
    build = ActiveSupport::Notifications.instrument('build.pi_board', project: @view.project.id) { PiBoardData.new(@view, @urls).build }
    # Named by what it shows: a rebuild of the same board is the same build.
    name = @grid.stamp.first(12)
    read(build.merge(build: name, version: version, checks: checks, versions: versions, built_at: Time.current,
                     since: version, history: []))
  end

  # The state with the time it was read at (:read_at), which the version of its
  # data says as well (.answer). A change that is committed while a state is
  # read, or just before, can be in its data already, under the version before
  # it: its entry in the log is written after the commit. Every process reads at
  # another moment, so their states of one version can differ in just these
  # changes. The log says when a change was made, which is before its commit
  # (PiBoardChangeHooks): a change made before this time may be in the state,
  # any other is not.
  def read(state)
    state = state.merge(read_at: Time.current)
    state.merge(data: state[:data].merge(version: self.class.version(state)))
  end

  def projects
    @projects ||= @grid.scope.projects.ids
  end
end
