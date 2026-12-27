# frozen_string_literal: true

# Whether the plugin caches: Rails' own switch, so the board caches exactly when
# Redmine does (on in production, off in tests).
module PiBoardCache
  def self.enabled? = ActionController::Base.perform_caching
end
