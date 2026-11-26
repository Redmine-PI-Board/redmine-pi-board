# frozen_string_literal: true

require_relative '../test_helper'

# PB-909: the board states of a process, the least recently used dropped first,
# and one update of a state at a time.
class PiBoardStateStoreTest < ActiveSupport::TestCase
  def setup
    PiBoardStateStore.clear
  end

  def teardown
    PiBoardStateStore.clear
  end

  def test_keeps_the_most_recently_used_states
    (PiBoardStateStore::MAX + 1).times { |n| PiBoardStateStore.write("key #{n}", n) }
    assert_nil PiBoardStateStore.read('key 0')
    assert_equal 1, PiBoardStateStore.read('key 1')

    PiBoardStateStore.write('another', :x) # key 1 was just read, key 2 goes
    assert_equal 1, PiBoardStateStore.read('key 1')
    assert_nil PiBoardStateStore.read('key 2')
  end

  # PB-908: which state was just updated to which version, for the refreshes that follow it.
  def test_knows_when_a_state_was_updated
    PiBoardStateStore.write('state', :s)
    PiBoardStateStore.updated('state', 7)

    assert PiBoardStateStore.updated_after?('state', 7, 1.second.ago)
    assert_not PiBoardStateStore.updated_after?('state', 8, 1.second.ago)
    assert_not PiBoardStateStore.updated_after?('other', 7, 1.second.ago)
    travel(3.seconds) { assert_not PiBoardStateStore.updated_after?('state', 7, 2.seconds.ago) }
  end

  # Several boards that refresh at the same moment: one updates the state, the
  # others wait for it instead of updating it again.
  def test_an_update_waits_for_another_of_the_same_state
    order = Queue.new
    first = Thread.new { PiBoardStateStore.locked('state') { order << :first_in; sleep 0.2; order << :first_out } }
    sleep 0.05 until order.size == 1
    second = Thread.new { PiBoardStateStore.locked('state') { order << :second } }
    [first, second].each(&:join)

    assert_equal [:first_in, :first_out, :second], Array.new(3) { order.pop }
  end
end
