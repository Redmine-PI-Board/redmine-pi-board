# frozen_string_literal: true

# The board states of this Redmine process (PiBoardState). A state
# is a large Ruby structure that every refresh of a board reads: kept in the
# process it costs nothing to read, where Redmine's file cache would inflate and
# unmarshal it for every check (180 KB packed at 2,250 cards). Each process keeps
# its own: a state is complete at its version and the change log brings any state
# up to date, so processes never need to share one. A restart starts empty.
#
# Updates of one state run one at a time (a lock per key, one of 64 by its
# hash): another state rarely waits.
class PiBoardStateStore
  # States kept per process, the least recently used go first. A state of 2,250
  # cards takes about 5 MB (measured in the load test).
  MAX = 20
  LOCKS = Array.new(64) { Mutex.new }

  @states = {}
  # When a state was last brought to logged changes, per key: [version, time].
  @checks = {}
  # The compressed data of a state, per key: [state, bytes].
  @gzips = {}
  @mutex = Mutex.new

  class << self
    # Runs the block while no other thread of this process updates this state.
    def locked(key, &)
      LOCKS[key.hash % LOCKS.size].synchronize(&)
    end

    def read(key)
      @mutex.synchronize do
        state = @states.delete(key)
        @states[key] = state if state # now the most recently used
      end
    end

    # Remembers that the state of this key was just brought to this version.
    def checked(key, version)
      @mutex.synchronize { @checks[key] = [version, Time.current] if @states.key?(key) }
    end

    # Whether the state of this key was brought to this version after a time.
    def checked_after?(key, version, after)
      checked_version, at = @mutex.synchronize { @checks[key] }
      checked_version == version && !at.nil? && at > after
    end

    # The compressed data of this state, made by the block once while the
    # state is the one kept for its key.
    def gzip(key, state)
      kept, bytes = @mutex.synchronize { @gzips[key] }
      return bytes if kept.equal?(state)

      bytes = yield
      @mutex.synchronize { @gzips[key] = [state, bytes] if @states[key].equal?(state) }
      bytes
    end

    def write(key, state)
      @mutex.synchronize do
        @states.delete(key)
        @states[key] = state
        @gzips.delete(key)
        forget(@states.shift.first) while @states.size > MAX
      end
    end

    def clear
      @mutex.synchronize do
        @states.clear
        @checks.clear
        @gzips.clear
      end
    end

    private

    def forget(key)
      @checks.delete(key)
      @gzips.delete(key)
    end
  end
end
