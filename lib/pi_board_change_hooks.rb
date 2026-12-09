# frozen_string_literal: true

# Model callbacks for the open boards: after a change to an issue or a relation
# is committed, made on the board or anywhere else in Redmine, the change is
# recorded for the boards that can show it (PiBoardChange), those
# boards are told over their websocket (PiBoardLiveUpdates) and their
# data is brought up to date ahead (PiBoardPrerender). They never change
# a record of Redmine, and a failure never affects the change itself.
module PiBoardChangeHooks
  # The callbacks of a model whose changes the boards show. The time of a change
  # is taken when it is made, inside its transaction, so it is never after the
  # commit: a state of a board that was read before that time cannot have the
  # change (PiBoardState).
  def self.install(base)
    [:after_save, :after_destroy, :after_touch].each { |made| base.public_send(made) { @pi_board_change_made_at = Time.current } }
    base.after_commit :pi_board_changed
  end

  # changes: [[project id, issue id], ...] of the issues that changed, made at
  # this time. The boards are looked up once for all three.
  def self.changed(changes, made_at)
    boards = PiBoardScope.boards_for(changes.filter_map(&:first).uniq)
    return if boards.empty?

    record(changes, made_at)
    PiBoardLiveUpdates.boards_changed(boards)
    PiBoardPrerender.boards_changed(boards)
  rescue StandardError => e
    Rails.logger.warn("PI board change not handled: #{e.class}: #{e.message}")
  end

  def self.record(changes, made_at)
    PiBoardChange.record(changes, made_at)
  rescue StandardError => e
    Rails.logger.warn("PI board change not recorded: #{e.class}: #{e.message}")
  end
  private_class_method :record

  module Issue
    def self.included(base) = PiBoardChangeHooks.install(base)

    private

    # In the issue's project and, after a move, in its previous one.
    def pi_board_changed
      PiBoardChangeHooks.changed([project_id, project_id_previously_was].compact.uniq.map { |project| [project, id] }, @pi_board_change_made_at)
    end
  end

  module Relation
    def self.included(base) = PiBoardChangeHooks.install(base)

    private

    # Both issues change: their dependencies and warnings.
    def pi_board_changed
      PiBoardChangeHooks.changed(::Issue.where(id: [issue_from_id, issue_to_id]).pluck(:project_id, :id), @pi_board_change_made_at)
    end
  end
end
