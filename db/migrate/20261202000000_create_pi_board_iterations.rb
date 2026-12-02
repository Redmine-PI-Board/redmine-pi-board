# frozen_string_literal: true

# The plugin's own calendar of PIs and iterations, for installations whose
# versions are releases and whose issues carry the PI and the iteration in custom
# fields. Administrators maintain it; a board reads it when the setting
# "Calendar" says so. A PI is the name its issues carry, e.g. "2026-PI4".
class CreatePiBoardIterations < ActiveRecord::Migration[8.1]
  def change
    create_table :pi_board_iterations do |t|
      t.string :pi, null: false
      t.integer :number, null: false
      t.date :start_date
      t.date :end_date, null: false
      t.boolean :locked, null: false, default: false
      t.timestamps
      t.index [:pi, :number], unique: true
    end
  end
end
