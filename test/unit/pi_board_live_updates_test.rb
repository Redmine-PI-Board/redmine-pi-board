# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# After a change to an issue or a relation, the boards that can show it
# get a "changed" message, and only while live updates are switched on.
class PiBoardLiveUpdatesTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def live(board, &)
    with_settings(plugin_redmine_pi_board: board.settings.merge('live_updates' => '1'), &)
  end

  def expect_message(project)
    PiBoardCable.server.expects(:broadcast).with("pi_board:project:#{project.id}", { changed: true }).at_least_once
  end

  def defaults = PiBoardSettings.new(Redmine::Plugin.find(:redmine_pi_board).settings[:default])

  def test_a_new_installation_has_live_updates_and_a_check_every_two_seconds
    assert defaults.live_updates?
    assert_equal 2, defaults.refresh_interval
  end

  # Under its default settings every open board would hold a Redmine process.
  def test_on_passenger_live_updates_start_switched_off
    assert_not PiBoardCable.on_passenger?
    Object.const_set(:PhusionPassenger, Module.new)
    assert PiBoardCable.on_passenger?
  ensure
    Object.send(:remove_const, :PhusionPassenger)
  end

  # Whatever the defaults are now: what was saved, and what an older version saved without one of the two.
  def test_saved_settings_stay_as_they_are
    { { 'live_updates' => '0', 'refresh_interval' => '30' } => [false, 30], { 'live_updates' => '1', 'refresh_interval' => '10' } => [true, 10],
      { 'team_source' => 'custom_field' } => [false, 30] }.each do |saved, (live, interval)|
      with_settings(plugin_redmine_pi_board: saved) do
        assert_equal [live, interval], [PiBoardSettings.current.live_updates?, PiBoardSettings.current.refresh_interval]
      end
    end
  end

  def cable_adapter_on(database_adapter)
    Rails.env.stubs(:test?).returns(false)
    config = ActiveRecord::DatabaseConfigurations::HashConfig.new('production', 'primary', adapter: database_adapter)
    ActiveRecord::Base.stubs(:connection_db_config).returns(config)
    PiBoardCable.adapter
  end

  # PostgreSQL's notifications reach the boards of every Redmine process, the in-process adapter only those of one.
  def test_live_updates_go_through_postgresql_on_postgresql_and_in_process_otherwise
    assert_equal 'postgresql', cable_adapter_on('postgresql')
    assert_equal 'async', cable_adapter_on('mysql2')
    assert_equal 'async', cable_adapter_on('sqlite3')
  end

  OpenBoard = Struct.new(:closed) do
    def close(reason:) = closed << reason
  end

  # Only then may a board that listens stop asking by itself.
  def test_messages_reach_the_boards_of_every_process_only_with_postgresql
    cable_adapter_on('postgresql')
    assert_predicate PiBoardCable, :every_process?
    cable_adapter_on('mysql2')
    assert_not_predicate PiBoardCable, :every_process?
  end

  # With Rails' own adapter, because the plugin overrides one of its methods, and a listener whose connection
  # PostgreSQL ends, as it does when it is restarted. The "FATAL: terminating connection" in the output is that.
  def test_a_restart_of_the_database_closes_the_websockets_and_not_redmine
    skip 'only PostgreSQL has a listener' unless ActiveRecord::Base.connection.adapter_name == 'PostgreSQL'

    PiBoardCable.stubs(:adapter).returns('postgresql')
    server = ActionCable::Server::Base.new(config: PiBoardCable.send(:config))
    server.add_connection(OpenBoard.new(closed = Queue.new))
    assert listening?(server)
    listener = server.pubsub

    end_connections_of(listener)

    assert_equal 'server_restart', closed.pop(timeout: 10)
    Timeout.timeout(10) { sleep 0.01 while server.pubsub.equal?(listener) }
    assert listening?(server), 'the next board starts a new listener'
  ensure
    server&.restart
  end

  def listening?(server)
    ready = Queue.new
    server.pubsub.subscribe('board', -> {}, -> { ready << true })
    ready.pop(timeout: 10)
  end

  def end_connections_of(listener)
    name = ActiveRecord::Base.connection.quote(listener.identifier)
    ActiveRecord::Base.connection.execute("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = #{name}")
  end

  def test_tests_use_the_test_adapter
    assert_equal 'test', PiBoardCable.adapter
  end

  def test_a_changed_issue_tells_the_board_of_its_project
    with_backlog_board do |board|
      task = board.task
      live(board) do
        expect_message(board.project)
        task.update!(subject: 'Changed elsewhere in Redmine')
      end
    end
  end

  def test_the_board_of_a_parent_project_is_told_too
    with_backlog_board do |board|
      child = Project.generate_with_parent!(board.project)
      child.trackers = board.project.trackers
      task = board.task
      task.update_column(:project_id, child.id)
      live(board) do
        expect_message(board.project)
        task.reload.update!(subject: 'Changed in the subproject')
      end
    end
  end

  def test_a_new_relation_tells_the_board
    with_backlog_board do |board|
      first = board.task
      second = board.task
      live(board) do
        expect_message(board.project)
        IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      end
    end
  end

  def test_nothing_is_sent_while_live_updates_are_off
    with_backlog_board do |board|
      PiBoardCable.server.expects(:broadcast).never
      board.task.update!(subject: 'Changed')
    end
  end

  def test_a_project_without_the_board_module_gets_nothing
    with_backlog_board do |board|
      board.project.enabled_module_names = board.project.enabled_module_names - ['program_board']
      task = board.task
      live(board) do
        PiBoardCable.server.expects(:broadcast).never
        task.update!(subject: 'Changed')
      end
    end
  end

  def test_a_failing_broadcast_does_not_stop_the_change
    with_backlog_board do |board|
      task = board.task
      live(board) do
        PiBoardCable.server.stubs(:broadcast).raises(IOError, 'adapter down')
        assert task.update(subject: 'Saved anyway')
      end
      assert_equal 'Saved anyway', task.reload.subject
    end
  end

  def test_a_change_log_that_cannot_be_written_stops_neither_the_change_nor_the_live_update
    with_backlog_board do |board|
      task = board.task
      live(board) do
        PiBoardChange.stubs(:record).raises(ActiveRecord::StatementInvalid, 'disk full')
        Rails.logger.stubs(:warn)
        Rails.logger.expects(:warn).with(regexp_matches(/\API board change not recorded: .*disk full/))
        expect_message(board.project)
        assert task.update(subject: 'Saved anyway')
      end
      assert_equal 'Saved anyway', task.reload.subject
    end
  end

  def test_a_failing_look_up_of_the_boards_does_not_stop_the_change
    with_backlog_board do |board|
      task = board.task
      live(board) do
        PiBoardScope.stubs(:boards_for).raises(ActiveRecord::StatementInvalid, 'connection lost')
        Rails.logger.stubs(:warn)
        Rails.logger.expects(:warn).with(regexp_matches(/\API board change not handled: .*connection lost/))
        assert task.update(subject: 'Saved anyway')
      end
      assert_equal 'Saved anyway', task.reload.subject
    end
  end

  # The boards of a change are looked up once for the change log and the
  # live update.
  def test_the_boards_of_a_change_are_looked_up_once
    with_backlog_board do |board|
      task = board.task
      live(board) do
        PiBoardScope.expects(:boards_for).once.returns([board.project])
        task.update!(subject: 'Looked up once')
      end
    end
  end
end
