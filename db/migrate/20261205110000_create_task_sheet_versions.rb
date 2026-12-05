# Keeps a history of the task sheets uploaded for a task definition, with a
# one-line note from the convenor on what changed in each upload.
class CreateTaskSheetVersions < ActiveRecord::Migration[8.0]
  def change
    create_table :task_sheet_versions do |t|
      t.references :task_definition, null: false, index: true
      t.integer :version, null: false # 1, 2, 3 ... in upload order
      t.string :note, limit: 200 # what changed in this upload
      t.references :uploaded_by, null: true, index: true # the user who uploaded it

      t.timestamps
    end

    add_index :task_sheet_versions, [:task_definition_id, :version], unique: true
  end
end
