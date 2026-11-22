# frozen_string_literal: true

# YJIT, Ruby's built-in just-in-time compiler, on request of the administrator
# (PB-908, setting "Speed up Ruby (YJIT)"). It makes all Ruby code faster, with
# more memory per process. YJIT is a setting of the whole Ruby process, so it
# speeds up all of Redmine, not only the board, and once on it stays on until
# the process ends. The preferred way remains to start Ruby with it
# (RUBY_YJIT_ENABLE=1); this is for those who cannot change how Redmine starts.
module PiBoardYjit
  # Whether this Ruby has YJIT and can turn it on while running (Ruby 3.3 and later).
  def self.available?
    defined?(RubyVM::YJIT) && RubyVM::YJIT.respond_to?(:enable)
  end

  def self.enabled?
    available? && RubyVM::YJIT.enabled?
  end

  # Turns YJIT on in this process if the setting asks for it. Called with every
  # board request, so each Redmine process turns it on with its next one.
  def self.apply(settings = PiBoardSettings.current)
    return unless settings.yjit? && available? && !RubyVM::YJIT.enabled?

    RubyVM::YJIT.enable
    Rails.logger.info('PI board: YJIT turned on in this process (setting "Speed up Ruby (YJIT)")')
  rescue StandardError => e
    Rails.logger.warn("PI board: YJIT not turned on: #{e.class}: #{e.message}")
  end
end
