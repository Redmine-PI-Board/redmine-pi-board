# frozen_string_literal: true

# The open boards of this Redmine process that show the same: one view of a board, to people whose rights give them the
# same state (PiBoardStateKey). After a change, what differs from what they were sent last is worked out once for all of
# them and sent over their websockets, as the answer they would get. With the version in it (PiBoardParts.version) a
# board can tell whether it shows everything then. If not, because it missed something, it asks for itself, as every board
# without an audience does (pi_board.js).
#
# Nobody is sent what they may not see. The changes are worked out as for a request of one of them, whose key must still
# be that of all. After that, right before they are sent, what decides the rights of each is compared with what it was
# before their key was worked out (PiBoardRights). Whoever's rights are not the same any more is only told that something
# changed, and so is everybody after an error. People whose view follows from more than that belong to no audience, as
# those with a role for own issues only.
class PiBoardAudience
  # Seconds until the first change is worked out: a new task is logged several times in a row.
  COLLECT = 0.01
  # Seconds between two messages: what changes meanwhile goes into the next one, and requests get their turn.
  REST = 0.1

  # What a board shows if its user asks now. share: what it has in common with others, nil if nothing can be shared.
  Shown = Data.define(:share, :state, :parts) do
    def stamps = parts.transform_values(&:stamp)
  end

  @boards = Set.new # every listening board of this process (PiBoardChannel)
  @changed = Set.new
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
        Rails.application.executor.wrap { ActiveRecord::Base.uncached { tell } }
        sleep REST
      end
    end

    # Tells the boards of the changed projects: an audience what changed, every other board that something did.
    def tell
      # Off the list before anything is read: what changes from now on is told by the next call.
      projects, boards = @mutex.synchronize { [@changed.to_a.tap { @changed.clear }, @boards.to_a] }
      Setting.check_cache # as for each request
      projects.each do |project|
        alone, together = boards.select { |board| board.project.id == project }.partition { |board| !board.audience }
        alone.each { |board| board.tell(PiBoardLiveUpdates::MESSAGE) }
        together.group_by(&:audience).each { |audience, its| audience.tell(its) }
        gather(alone.select { |board| board.audience.nil? })
      end
    end

    # What a board shows to its user, looked up as for a request; nil if they may not see it any more.
    def shown_on(board)
      User.current = User.active.find_by(id: board.current_user.id)
      project = Project.find_by(id: board.project.id)
      return unless project && User.current.logged? && User.current.allowed_to?(:view_program_board, project)

      I18n.with_locale(board.locale(User.current)) do
        view = PiBoardView.new(project, board.view_params, current_pi: false)
        asked = PiBoardState.for(view, board.script_name) if view.pi
        Shown.new(state: asked.current, parts: asked.parts, share: ([asked.key.to_s, view.to_params] if asked.key&.shared?)) if asked
      end
    ensure
      User.current = nil
    end

    private

    # Finds these boards an audience for the next change. Their rights are read before their keys are worked out: if they
    # change in between, the next message finds them changed.
    def gather(boards)
      return if boards.empty?

      or_later do
        rights = PiBoardRights.of(boards)
        boards.each { |board| or_later { join(board, rights[board]) } }
      end
    end

    # audience false: the board shares nothing and is only told that something changed, as long as it is open.
    def join(board, rights)
      board.rights = rights or return
      shown = shown_on(board) or return
      board.audience = shown.share ? audiences.find { |audience| audience.share == shown.share } || new(shown) : false
    end

    # After an error the next change is another try; one board's error is none of the others'.
    def or_later
      yield
    rescue StandardError => e
      Rails.logger.warn("PI board without an audience: #{e.class}: #{e.message}")
    end

    def audiences = @mutex.synchronize { @boards.filter_map(&:audience) }
  end

  # The board state's key and the view of its boards.
  attr_reader :share

  def initialize(shown)
    @share = shown.share
    @stamps = shown.stamps
  end

  # Sends its boards what changed since the last time, and how far that is if they show none of it: whoever made the
  # change waits for that.
  def tell(boards)
    shown = self.class.shown_on(boards.first)
    return dismiss(boards) unless shown && shown.share == share

    changes = { answer: PiBoardParts.answer(shown.parts, @stamps, shown.state.seen) }
    rights = PiBoardRights.of(boards)
    same, others = boards.partition { |board| rights[board] && rights[board] == board.rights }
    same.each { |board| board.tell(changes) }
    dismiss(others)
    @stamps = shown.stamps
  rescue StandardError => e
    Rails.logger.warn("PI board changes not sent: #{e.class}: #{e.message}")
    dismiss(boards)
  end

  private

  def dismiss(boards)
    boards.each do |board|
      board.audience = nil
      board.tell(PiBoardLiveUpdates::MESSAGE)
    end
  end
end
