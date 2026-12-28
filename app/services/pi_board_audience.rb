# frozen_string_literal: true

# Open boards that show the same: one view of a board, to people whose rights give them the same state
# (PiBoardStateKey). After a change, what differs from what they were sent last is worked out once for all of them and
# sent over their websockets, as the answer they would get. With the version in it (PiBoardParts.version) a board can
# tell whether it shows everything then. If not, because it missed something, it asks for itself, as every board without
# an audience does (pi_board_refresh.js).
#
# Nobody is sent what they may not see. The changes are worked out as for a request of one of them, whose key must still
# be that of all. After that, right before they are sent, what decides the rights of each is compared with what it was
# before their key was worked out (PiBoardRights). Whoever's rights are not the same any more is only told that something
# changed, and so is everybody after an error. People whose view follows from more than that belong to no audience, as
# those with a role for own issues only.
class PiBoardAudience
  # What a board shows if its user asks now. share: what it has in common with others, nil if nothing can be shared.
  Shown = Data.define(:share, :state, :parts) do
    def stamps = parts.transform_values(&:stamp)
  end

  # What a board shows to its user, looked up as for a request; nil if they may not see it any more.
  def self.shown_on(board)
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

  # The board state's key and the view of its boards.
  attr_reader :share

  def initialize(shown)
    @share = shown.share
    @stamps = shown.stamps
  end

  # Sends its boards what changed since the last time, and how far that is if they show none of it: whoever made the
  # change waits for that.
  def send_changes(boards)
    shown = self.class.shown_on(boards.first)
    return dismiss(boards) unless shown && shown.share == share

    changes = { answer: PiBoardParts.answer(shown.parts, @stamps, shown.state.seen) }
    rights = PiBoardRights.of(boards)
    same, others = boards.partition { |board| rights[board] && rights[board] == board.rights }
    same.each { |board| board.deliver(changes) }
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
      board.deliver(PiBoardLiveUpdates::MESSAGE)
    end
  end
end
