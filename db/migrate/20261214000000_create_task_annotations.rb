class CreateTaskAnnotations < ActiveRecord::Migration[8.0]
  def change
    create_table :task_annotations do |t|
      t.references :task, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true

      # Which upload of the submission PDF this annotation was made on. Matches
      # tasks.file_uploaded_at at the time, so a resubmission hides old annotations.
      t.datetime :submission_uploaded_at

      t.string :kind, null: false
      t.integer :page, null: false

      # Position as fractions of the page (0..1, top-left origin), so it is
      # independent of zoom and screen size.
      t.float :x, null: false
      t.float :y, null: false
      t.float :width, null: false, default: 0
      t.float :height, null: false, default: 0

      t.text :comment
      # The serialized pdf.js editor (highlights and drawings), used to redraw it.
      t.text :editor_data, size: :medium

      t.timestamps
    end

    add_index :task_annotations, [:task_id, :submission_uploaded_at]
  end
end
