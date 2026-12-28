# frozen_string_literal: true

# The board states of this Redmine process (PiBoardState). A state is a large Ruby structure that every refresh
# reads: kept in the process it costs nothing to read. Each process keeps its own: comparing with Redmine brings
# any state up to date, so processes never need to share one. A restart starts empty. States are never changed:
# an update makes a new one, so a reader needs no lock.
#
# Updates of one state run one at a time (a lock per key, one of 64 by its hash): another state rarely waits.
class PiBoardStateStore
  # States kept per process, the least recently used go first.
  MAX = 20
  LOCKS = Array.new(64) { Mutex.new }

  @states = {}
  @special = Hash.new(Set.new.freeze)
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

    def write(key, state)
      @mutex.synchronize do
        @states.delete(key)
        @states[key] = state
        @states.shift while @states.size > MAX
      end
    end

    # What is known of the board of a project that people with the same roles in it may see differently
    # (PiBoardSnapshot#special). It only grows: something that is no longer special does no harm.
    def special(project_id)
      @mutex.synchronize { @special[project_id] }
    end

    def add_special(project_id, special)
      @mutex.synchronize { special <= @special[project_id] ? @special[project_id] : @special[project_id] = (@special[project_id] | special).freeze }
    end

    def clear
      @mutex.synchronize do
        @states.clear
        @special.clear
      end
    end
  end
end
