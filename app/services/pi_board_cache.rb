# frozen_string_literal: true

# Whether and where the plugin caches: Rails' own switch and store, so the board
# caches exactly when and where Redmine does (on in production, off in tests).
module PiBoardCache
  def self.enabled? = ActionController::Base.perform_caching
  def self.store = Rails.cache
end
