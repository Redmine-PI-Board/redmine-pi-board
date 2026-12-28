# frozen_string_literal: true

# The open boards of this Redmine process that listen for changes (PiBoardChannel). One thread tells them, whoever made
# the change: those that show the same (PiBoardAudience) get what changed, every other board only that something did. It
# then finds the others an audience for the next change, if they can have one.
class PiBoardOpenBoards
  # Seconds until the first change is worked out: a new task is logged several times in a row.
  COLLECT = 0.01
  # Seconds between two messages: what changes meanwhile goes into the next one, and requests get their turn.
  REST = 0.1

  @boards = Set.new
  @changed = Set.new # the numbers of the projects whose boards are not told yet
  @mutex = Mutex.new
  @worker = Concurrent::SingleThreadExecutor.new

  class << self
    def listen(board) = @mutex.synchronize { @boards << board }
    def leave(board) = @mutex.synchronize { @boards.delete(board) }

    # All boards of a project hear of a change at the same moment and call this; the first one wakes the worker.
    def changed(project)
      return unless @mutex.synchronize { @changed.empty?.tap { @changed << project.id } }

      @worker.post do
        sleep COLLECT
        # Off the list before anything is read: what changes from now on is told by the next call.
        projects = @mutex.synchronize { @changed.to_a.tap { @changed.clear } }
        Rails.application.executor.wrap { ActiveRecord::Base.uncached { tell_of_changes(projects) } }
        sleep REST
      rescue StandardError => e # the thread pool would drop it without a word
        Rails.logger.warn("PI board changes not told: #{e.class}: #{e.message}")
      end
    end

    # Tells the boards of these projects, given by their numbers.
    def tell_of_changes(projects)
      boards = @mutex.synchronize { @boards.to_a }
      Setting.check_cache # as for each request
      projects.each do |project|
        alone, together = boards.select { |board| board.project.id == project }.partition { |board| !board.audience }
        alone.each { |board| board.deliver(PiBoardLiveUpdates::MESSAGE) }
        together.group_by(&:audience).each { |audience, its| audience.send_changes(its) }
        find_audiences(alone.select { |board| board.audience.nil? })
      end
    end

    private

    # Finds these boards an audience for the next change. Their rights are read before their keys are worked out: if they
    # change in between, the next message finds them changed.
    def find_audiences(boards)
      return if boards.empty?

      or_later do
        rights = PiBoardRights.of(boards)
        boards.each { |board| or_later { find_audience(board, rights[board]) } }
      end
    end

    # audience false: the board shares nothing and is only told that something changed, as long as it is open.
    def find_audience(board, rights)
      return unless rights

      board.rights = rights
      shown = PiBoardAudience.shown_on(board)
      return unless shown

      board.audience = shown.share ? audience_of(shown) : false
    end

    def audience_of(shown)
      audiences = @mutex.synchronize { @boards.filter_map(&:audience) }
      audiences.find { |audience| audience.share == shown.share } || PiBoardAudience.new(shown)
    end

    # After an error the next change is another try; one board's error is none of the others'.
    def or_later
      yield
    rescue StandardError => e
      Rails.logger.warn("PI board without an audience: #{e.class}: #{e.message}")
    end
  end
end
