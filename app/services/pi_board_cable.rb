# frozen_string_literal: true

# The plugin's own Action Cable server for live updates, mounted at
# /pi_board/cable. Redmine loads Action Cable but configures no adapter, so the
# plugin keeps its own server and leaves Redmine's /cable and other plugins
# alone. The adapter is PostgreSQL's LISTEN/NOTIFY when Redmine runs on
# PostgreSQL, which reaches every process, otherwise the in-process one, which
# reaches the boards of one process; polling covers what it misses.
class PiBoardCable
  # Action Cable's listener ends the whole Redmine process when it loses its connection to the database, as
  # when PostgreSQL is restarted. With this it closes the websockets instead: the boards go on polling, and
  # the first one that connects again starts a new listener.
  module Reconnect
    def with_subscriptions_connection
      super
    rescue StandardError => e
      Rails.logger.warn("PI board live updates interrupted: #{e.class}: #{e.message}")
      # In another thread, because the restart waits until this one, the listener's, has ended.
      @server.event_loop.post { @server.restart }
    end
  end

  def self.server
    @server ||= ActionCable::Server::Base.new(config: config)
  end

  def self.config
    ActionCable::Server::Configuration.new.tap do |config|
      config.cable = { 'adapter' => adapter }
      config.connection_class = -> { PiBoardConnection }
      config.logger = Rails.logger
      config.worker_pool_size = 2
      def config.pubsub_adapter = Class.new(super) { prepend Reconnect }
    end
  end
  private_class_method :config

  def self.adapter
    return 'test' if Rails.env.test?

    ActiveRecord::Base.connection_db_config.adapter.to_s.start_with?('postgres') ? 'postgresql' : 'async'
  end
end
