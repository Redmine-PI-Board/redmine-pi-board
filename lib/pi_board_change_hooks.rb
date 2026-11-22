# Model callbacks for the open boards: after a change to an issue or a relation
# is committed, made on the board or anywhere else in Redmine, the boards that
# can show it are told over their websocket (PB-907, PiBoardLiveUpdates) and
# their data is rendered ahead (PB-908, PiBoardPrerender). They only notify and
# never change a record.
module PiBoardChangeHooks
  def self.projects_changed(project_ids)
    PiBoardLiveUpdates.projects_changed(project_ids)
    PiBoardPrerender.projects_changed(project_ids)
  end

  module Issue
    def self.included(base)
      base.after_commit :pi_board_changed
    end

    private

    # The issue's project and, after a move, its previous one.
    def pi_board_changed
      PiBoardChangeHooks.projects_changed([project_id, project_id_previously_was].compact.uniq)
    end
  end

  module Relation
    def self.included(base)
      base.after_commit :pi_board_changed
    end

    private

    def pi_board_changed
      PiBoardChangeHooks.projects_changed(::Issue.where(id: [issue_from_id, issue_to_id]).distinct.pluck(:project_id))
    end
  end
end
