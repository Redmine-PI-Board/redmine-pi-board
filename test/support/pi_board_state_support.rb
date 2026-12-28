# frozen_string_literal: true

# Controller tests of the board's state: caching is off in Redmine's
# test environment, so they switch it on, and count full builds and updates by
# their notifications.
module PiBoardStateSupport
  def setup_state_cache
    PiBoardCache.stubs(:enabled?).returns(true)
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

  # The board's refresh: the answer to a browser that shows this ({ 'seen', 'stamps', 'parts' }, as the
  # answers before left it; nil: nothing yet), or nil when all of it is current or the user may not see it.
  def refresh(board, shown = nil, params = {})
    post :grid, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI, seen: shown&.fetch('seen') }.merge(params),
                body: (shown ? shown['stamps'] : {}).to_json
    answer = JSON.parse(response.body) if response.status == 200
    answer if answer && answer['stamps'].any?
  end

  # Runs the block as another Redmine process would: with states of its own,
  # kept in the given hash between its turns (PiBoardStateStore keeps the
  # states of one process). The states of this process are back afterwards.
  def in_another_process(kept)
    mine = [:@states, :@beyond_roles].index_with { |name| PiBoardStateStore.instance_variable_get(name) }
    mine.each { |name, hash| PiBoardStateStore.instance_variable_set(name, kept[name] ||= hash.dup.clear) }
    yield
  ensure
    mine.each { |name, hash| PiBoardStateStore.instance_variable_set(name, hash) }
  end

  # The answer of a refresh during which the block runs once, right after the
  # first query with this text: a change another request commits meanwhile.
  def refresh_with_change(board, shown, sql)
    changed = false
    change = lambda do |*, payload|
      next if changed || !query?(payload, sql)

      changed = true
      yield
    end
    ActiveSupport::Notifications.subscribed(change, 'sql.active_record') { refresh(board, shown) }
  end

  # Whether the query has this text; the databases quote names differently.
  def query?(payload, sql)
    payload[:sql].delete('`"').include?(sql.delete('"'))
  end

  # What the browser has after the refresh's answer: the parts it had, with those of the
  # answer in their place and without those that are gone (as pi_board_grid.js does it).
  def merge_answer(shown, answer)
    return shown || answer unless shown && answer

    gone = answer['stamps'].select { |_, stamp| stamp.nil? }.keys
    { **answer, 'stamps' => shown['stamps'].merge(answer['stamps']).except(*gone), 'parts' => shown['parts'].merge(answer['parts']).except(*gone) }
  end
end
