# frozen_string_literal: true

# The board states of this Redmine process (PB-909, PiBoardState). A state
# is a large Ruby structure that every refresh of a board reads: kept in the
# process it costs nothing to read, where Redmine's file cache would inflate and
# unmarshal it for every check (180 KB packed at 2,250 cards). Each process keeps
# its own: a state is complete at its version and the change log brings any state
# up to date, so processes never need to share one. A restart starts empty.
#
# Updates of one state run one at a time (a lock per key); other states are not
# held up.
class PiBoardStateStore
  # States kept per process, the least recently used go first. A state of 2,250
  # cards takes about 5 MB (measured on pi-test, PB-1003).
  MAX = 20
  LOCKS = Array.new(64) { Mutex.new }

  @states = {}
  # When a state was last updated by logged changes, per key: [version, time].
  @updates = {}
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

    # Remembers that the state of this key was just updated to this version.
    def updated(key, version)
      @mutex.synchronize { @updates[key] = [version, Time.current] if @states.key?(key) }
    end

    # Whether the state of this key was updated to this version after a time.
    def updated_after?(key, version, after)
      updated_version, at = @mutex.synchronize { @updates[key] }
      updated_version == version && !at.nil? && at > after
    end

    def write(key, state)
      @mutex.synchronize do
        @states.delete(key)
        @states[key] = state
        @updates.delete(@states.shift.first) while @states.size > MAX
      end
    end

    def clear
      @mutex.synchronize do
        @states.clear
        @updates.clear
      end
    end
  end
end
