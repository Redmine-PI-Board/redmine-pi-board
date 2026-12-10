# frozen_string_literal: true

# Controller tests of the board's state: caching is off in Redmine's
# test environment, so they switch it on with a memory store of their own, and
# count full builds and updates by their notifications.
module PiBoardStateSupport
  def setup_state_cache
    PiBoardCache.stubs(:enabled?).returns(true)
    PiBoardCache.stubs(:store).returns(ActiveSupport::Cache::MemoryStore.new)
    PiBoardStateStore.clear
  end

  def teardown_state_cache
    PiBoardStateStore.clear
  end

  # { build: n, update: n } while the block runs.
  def state_work(&)
    counts = Hash.new(0)
    counter = ->(name, *) { counts[name.split('.').first.to_sym] += 1 }
    ActiveSupport::Notifications.subscribed(counter, /\A(build|update)\.pi_board\z/, &)
    counts
  end

  # The board's refresh: the answer to the browser that has the data of a version
  # (nil: none yet), or nil when that data is current.
  def refresh(board, version = nil, params = {})
    get :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI, version: version }.merge(params)
    response.status == 204 ? nil : JSON.parse(response.body)
  end

  # Runs the block as another Redmine process would: with states of its own,
  # kept in the given hash between its turns (PiBoardStateStore keeps the
  # states of one process). The states of this process are back afterwards.
  def in_another_process(kept)
    states = PiBoardStateStore.instance_variable_get(:@states)
    mine = states.dup
    states.replace(kept)
    yield
  ensure
    kept.replace(states)
    states.replace(mine)
  end

  # The answer of a refresh during which the block runs once, right after the
  # first query with this text: a change another request commits meanwhile.
  # The clock of the tests stands still, so it is moved on after the change:
  # the refresh ends later than the change was made.
  def refresh_with_change(board, version, sql)
    changed = false
    change = lambda do |*, payload|
      next if changed || !query?(payload, sql)

      changed = true
      yield
      travel 1.second
    end
    ActiveSupport::Notifications.subscribed(change, 'sql.active_record') { refresh(board, version) }
  end

  # Whether the query has this text; the databases quote names differently.
  def query?(payload, sql)
    payload[:sql].delete('`"').include?(sql.delete('"'))
  end

  # What the browser would show after the refresh's answer: the data, or the
  # data it had with the changed parts merged in (as pi_board_grid.js merges them).
  def merge_answer(data, answer)
    return answer unless answer['delta']

    delta = answer['delta']
    data = data.merge('version' => answer['version'], 'cards' => data['cards'].dup, 'rows' => data['rows'].map(&:dup))
    delta.fetch('cards', {}).each { |id, card| card ? data['cards'][id] = card : data['cards'].delete(id) }
    rows = data['rows'].index_by { |row| row['key'] }
    { 'cells' => 'cells', 'loads' => 'loads' }.each do |part, field|
      delta.fetch(part, []).each do |key, col, value|
        next unless rows[key]

        rows[key][field] = rows[key][field].dup
        rows[key][field][col] = value
      end
    end
    %w[backlog dependency_pairs panels].each { |part| data[part] = delta[part] if delta.key?(part) }
    data
  end
end
