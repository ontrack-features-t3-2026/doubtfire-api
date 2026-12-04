# frozen_string_literal: true

class AddPeerProgressIndicator < ActiveRecord::Migration[8.0]
  def up
    create_table :peer_progress_snapshots,
                 options: 'ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci' do |t|
      t.references :unit, null: false
      t.references :task_definition, null: false
      t.integer :target_grade, null: false

      t.decimal :submitted_percentage,
                precision: 5,
                scale: 2

      t.integer :cohort_size, null: false
      t.datetime :calculated_at, null: false
      t.integer :submitted_count
      t.json :status_counts

      t.timestamps
    end

    add_index :peer_progress_snapshots,
              [:unit_id, :task_definition_id, :target_grade],
              unique: true,
              name: 'idx_peer_progress_unit_task_grade'

    add_column :units,
               :peer_progress_enabled,
               :boolean,
               default: false,
               null: false

    add_column :users,
               :display_peer_progress,
               :boolean,
               default: true,
               null: false

    add_column :projects,
               :target_grade_changed_at,
               :datetime,
               default: -> { 'CURRENT_TIMESTAMP(6)' }

    execute <<~SQL
      UPDATE projects
      SET target_grade_changed_at = UTC_TIMESTAMP()
      WHERE target_grade_changed_at IS NULL
    SQL

    change_column_null :projects,
                       :target_grade_changed_at,
                       false
  end

  def down
    remove_column :projects, :target_grade_changed_at
    remove_column :users, :display_peer_progress
    remove_column :units, :peer_progress_enabled
    drop_table :peer_progress_snapshots
  end
end
