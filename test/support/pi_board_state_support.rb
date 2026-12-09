# frozen_string_literal: true

# Controller tests of the board's state: caching is off in Redmine's
# test environment, so they switch it on with a memory store of their own, and
# count full builds and updates by their notifications.
module PiBoardStateSupport
  def setup_state_cache
    @caching, @store = ProgramBoardsController.perform_caching, ProgramBoardsController.cache_store
    ProgramBoardsController.perform_caching = true
    ProgramBoardsController.cache_store = ActiveSupport::Cache::MemoryStore.new
    PiBoardStateStore.clear
  end

  def teardown_state_cache
    ProgramBoardsController.perform_caching = @caching
    ProgramBoardsController.cache_store = @store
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
