# frozen_string_literal: true

# PB-909. The change log of the boards: one numbered row per committed change
# to an issue or a relation, so an open board can be updated by the changes
# since the version it shows instead of being rebuilt. The plugin's own data:
# issues are never changed. Rows are short-lived and pruned (PiBoardChange).
class CreatePiBoardChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :pi_board_changes do |t|
      t.integer :project_id, null: false
      t.integer :issue_id, null: false
      t.datetime :created_at, null: false
      t.index [:project_id, :id]
      t.index :created_at
    end
  end
end
