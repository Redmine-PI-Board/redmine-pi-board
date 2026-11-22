# Model callbacks for live updates (PB-907): after a change to an issue or to a
# relation is committed, the open boards are told (PiBoardLiveUpdates). They
# only notify and never change a record.
module PiBoardLiveUpdateHooks
  module Issue
    def self.included(base)
      base.after_commit :pi_board_live_update
    end

    private

    def pi_board_live_update
      PiBoardLiveUpdates.issue_changed(self)
    end
  end

  module Relation
    def self.included(base)
      base.after_commit :pi_board_live_update
    end

    private

    def pi_board_live_update
      PiBoardLiveUpdates.relation_changed(self)
    end
  end
end
