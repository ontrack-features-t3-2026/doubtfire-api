# frozen_string_literal: true

class CreateSubmissionAnnotations < ActiveRecord::Migration[8.0]
  def change
    create_table :submission_annotations do |t|
      t.references :task, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :submission_history, null: true, foreign_key: true
      t.string :submission_version, null: false, default: 'current'
      t.string :file_name
      t.string :annotation_type, null: false
      t.integer :page_number, null: false
      t.float :x, null: false
      t.float :y, null: false
      t.float :width
      t.float :height
      t.text :rects_json
      t.text :selected_text
      t.string :color

      t.timestamps
    end

    add_index :submission_annotations, %i[task_id submission_version],
              name: 'index_submission_annotations_on_task_and_version'
  end
end
