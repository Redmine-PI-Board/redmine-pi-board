# frozen_string_literal: true

# Pre-renders the open boards after a change. Every change makes each
# open board ask for its data again, and the first board to ask brings the
# board's state up to date while the others wait for it (PiBoardState).
# Here a background job does it right after the change instead, for every view
# of the board someone had open recently. States are kept per process, so this
# helps the boards served by the process that runs the job: with Rails' default
# job adapter the one that saved the change.
#
# A view is what one user sees with one set of parameters and in one language
# (PiBoardView); users with the same permissions, language and view share one
# state (PiBoardStateKey), so each is rendered once. Without caching
# (development, tests) there is nothing to warm, and with Redmine's inline job
# adapter there is no background to render in. The list of recent views is
# kept in Rails' cache, which all processes share.
class PiBoardPrerender
  # A view counts as open while its board asked for it within this time: the
  # board's page, its refresh every 30 s by default, or a live update.
  RECENT = 10.minutes
  # Changes within this time make one job: a task and its feature are saved one
  # after the other, and a board change often saves several issues.
  GATHER = 1.second

  class << self
    # Remembers a view that was just shown (ProgramBoardsController).
    def viewed(view)
      return unless enabled?

      key = viewers_key(view.project)
      entry = { 'user_id' => User.current.id, 'params' => view.to_params.deep_stringify_keys, 'language' => ::I18n.locale.to_s }
      id = Digest::SHA256.hexdigest(entry.to_json)
      viewers = recent(cache.read(key) || {})
      return if viewers[id] && viewers[id]['at'] > now - 1.minute # remembered recently enough

      # ponytail: read-modify-write without a lock, two boards at the same moment can
      # forget one view; it is remembered again on its next refresh.
      cache.write(key, viewers.merge(id => entry.merge('at' => now)), expires_in: RECENT)
    rescue StandardError => e
      # Redmine's file store can fail when two requests write the same entry at
      # once; the board's page must not fail for a list of the pre-render.
      Rails.logger.warn("PI board view not remembered for the pre-render: #{e.class}: #{e.message}")
    end

    # The boards that can show a change get their views rendered again, once per
    # GATHER (PiBoardChangeHooks).
    def boards_changed(boards)
      return unless enabled?

      boards.each do |project|
        key = "pi_board/prerender/#{project.id}"
        # exist? honours the expiry; write(unless_exist:) does not with Redmine's
        # default file store, which keeps an expired entry on disk until it is read.
        next if cache.exist?(key)

        cache.write(key, true, expires_in: GATHER)
        PiBoardPrerenderJob.set(wait: GATHER).perform_later(project.id)
      end
    rescue StandardError, NotImplementedError => e
      Rails.logger.warn("PI board pre-render not scheduled: #{e.class}: #{e.message}")
    end

    # The views of a board someone had open recently: [user id, parameters, language].
    def views(project)
      recent(cache.read(viewers_key(project)) || {}).values.map { |entry| entry.values_at('user_id', 'params', 'language') }
    end

    private

    def enabled?
      PiBoardCache.enabled? && !PiBoardPrerenderJob.queue_adapter.is_a?(ActiveJob::QueueAdapters::InlineAdapter)
    end

    # Rails' cache, by default with Redmine a file store in tmp/cache.
    def cache
      PiBoardCache.store
    end

    def viewers_key(project)
      "pi_board/viewers/#{project.id}"
    end

    def recent(viewers)
      viewers.select { |_, entry| entry['at'] > now - RECENT }
    end

    def now
      Time.now.to_i
    end
  end
end
