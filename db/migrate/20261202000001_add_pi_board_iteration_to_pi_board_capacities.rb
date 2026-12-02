# frozen_string_literal: true

# A capacity belongs to an iteration of either calendar: a version, or an
# iteration of the plugin's own calendar, never both. The foreign key removes
# a capacity together with its iteration. Going back removes the capacities of
# the plugin's iterations, which the old table cannot hold.
class AddPiBoardIterationToPiBoardCapacities < ActiveRecord::Migration[8.1]
  def change
    change_column_null :pi_board_capacities, :version_id, true
    add_reference :pi_board_capacities, :pi_board_iteration, index: false, foreign_key: { on_delete: :cascade }
    add_index :pi_board_capacities, [:user_id, :pi_board_iteration_id], unique: true
    add_check_constraint :pi_board_capacities, '(version_id IS NULL) <> (pi_board_iteration_id IS NULL)',
                         name: 'pi_board_capacities_one_iteration'
    reversible { |direction| direction.down { execute 'DELETE FROM pi_board_capacities WHERE version_id IS NULL' } }
  end
end
