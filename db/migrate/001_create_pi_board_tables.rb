class CreatePiBoardTables < ActiveRecord::Migration[7.2]
  def change
    create_table :pi_board_program_increments do |t|
      t.integer :project_id, null: false
      t.string  :name, null: false
      t.date    :start_date, null: false
      t.date    :end_date, null: false
      t.timestamps
    end
    add_index :pi_board_program_increments, :project_id

    create_table :pi_board_iterations do |t|
      t.integer :program_increment_id, null: false
      t.string  :name, null: false
      t.date    :start_date, null: false
      t.date    :end_date, null: false
      t.integer :position, null: false, default: 1
      t.timestamps
    end
    add_index :pi_board_iterations, :program_increment_id

    create_table :pi_board_teams do |t|
      t.integer :project_id, null: false
      t.integer :group_id, null: false
      t.integer :position, null: false, default: 1
      t.timestamps
    end
    add_index :pi_board_teams, [:project_id, :group_id], unique: true

    create_table :pi_board_capacities do |t|
      t.integer :team_id, null: false
      t.integer :iteration_id, null: false
      t.decimal :hours, precision: 8, scale: 2, null: false, default: 0
      t.timestamps
    end
    add_index :pi_board_capacities, [:team_id, :iteration_id], unique: true

    create_table :pi_board_placements do |t|
      t.integer :issue_id, null: false
      t.integer :program_increment_id, null: false
      t.integer :team_id
      t.integer :iteration_id
      t.timestamps
    end
    add_index :pi_board_placements, [:issue_id, :program_increment_id], unique: true
    add_index :pi_board_placements, :program_increment_id
  end
end