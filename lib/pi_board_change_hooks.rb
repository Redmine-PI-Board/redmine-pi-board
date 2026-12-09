# frozen_string_literal: true

# Model callbacks for the open boards: after a change to an issue or a relation
# is committed, made on the board or anywhere else in Redmine, the change is
# recorded for the boards that can show it (PiBoardChange), those
# boards are told over their websocket (PiBoardLiveUpdates) and their
# data is brought up to date ahead (PiBoardPrerender). They never change
# a record of Redmine, and a failure never affects the change itself.
module PiBoardChangeHooks
  # changes: [[project id, issue id], ...] of the issues that changed.
  # The boards are looked up once for all three.
  def self.changed(changes)
    boards = PiBoardScope.boards_for(changes.filter_map(&:first).uniq)
    return if boards.empty?

    record(changes)
    PiBoardLiveUpdates.boards_changed(boards)
    PiBoardPrerender.boards_changed(boards)
  rescue StandardError => e
    Rails.logger.warn("PI board change not handled: #{e.class}: #{e.message}")
  end

  def self.record(changes)
    PiBoardChange.record(changes)
  rescue StandardError => e
    Rails.logger.warn("PI board change not recorded: #{e.class}: #{e.message}")
  end
  private_class_method :record

  module Issue
    def self.included(base)
      base.after_commit :pi_board_changed
    end

    private

    # In the issue's project and, after a move, in its previous one.
    def pi_board_changed
      PiBoardChangeHooks.changed([project_id, project_id_previously_was].compact.uniq.map { |project| [project, id] })
    end
  end

  module Relation
    def self.included(base)
      base.after_commit :pi_board_changed
    end

    private

    # Both issues change: their dependencies and warnings.
    def pi_board_changed
      PiBoardChangeHooks.changed(::Issue.where(id: [issue_from_id, issue_to_id]).pluck(:project_id, :id))
    end
  end
end
