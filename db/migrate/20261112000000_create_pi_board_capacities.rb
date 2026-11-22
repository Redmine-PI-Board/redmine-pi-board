# frozen_string_literal: true

# PB-501. The plugin's only table: Redmine has no place for a person's capacity
# in an iteration. Users and versions have integer ids in Redmine. The foreign
# keys remove a capacity together with its user or version.
class CreatePiBoardCapacities < ActiveRecord::Migration[8.1]
  def change
    create_table :pi_board_capacities do |t|
      t.references :user, type: :integer, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :version, type: :integer, null: false, foreign_key: { on_delete: :cascade }
      t.decimal :days, precision: 6, scale: 2, null: false
      t.timestamps
      t.index [:user_id, :version_id], unique: true
    end
  end
end
