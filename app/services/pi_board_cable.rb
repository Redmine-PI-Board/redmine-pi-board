# frozen_string_literal: true

# The plugin's own Action Cable server for live updates, mounted at
# /pi_board/cable. Redmine loads Action Cable but configures no adapter, so the
# plugin keeps its own server and leaves Redmine's /cable and other plugins
# alone. The adapter is PostgreSQL's LISTEN/NOTIFY when Redmine runs on
# PostgreSQL, which reaches every process, otherwise the in-process one, which
# reaches the boards of one process; polling covers what it misses.
class PiBoardCable
  def self.server
    @server ||= ActionCable::Server::Base.new(config: config)
  end

  def self.config
    ActionCable::Server::Configuration.new.tap do |config|
      config.cable = { 'adapter' => adapter }
      config.connection_class = -> { PiBoardConnection }
      config.logger = Rails.logger
      config.worker_pool_size = 2
    end
  end
  private_class_method :config

  def self.adapter
    return 'test' if Rails.env.test?

    ActiveRecord::Base.connection_db_config.adapter.to_s.start_with?('postgres') ? 'postgresql' : 'async'
  end
end
