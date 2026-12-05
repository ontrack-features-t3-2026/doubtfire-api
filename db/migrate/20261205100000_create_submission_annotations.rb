# Annotations ("pins") placed by staff on a submitted PDF.
#
# Each pin belongs to exactly one version of a task's submitted PDF. The
# version is identified by the task's file_uploaded_at timestamp at the time
# the pin was placed, so a resubmission starts with a clean page and old pins
# stay attached to the PDF they were placed on.
class CreateSubmissionAnnotations < ActiveRecord::Migration[8.0]
  def change
    create_table :submission_annotations do |t|
      t.references :task, null: false, index: true
      t.references :user, null: false, index: true # the author of the pin
      t.references :task_comment, null: true, index: { unique: true }

      t.datetime :pdf_uploaded_at, null: false # identifies the submitted PDF version
      t.integer :page, null: false # 1-based page number
      t.decimal :x, precision: 7, scale: 6, null: false # 0..1 from the left edge
      t.decimal :y, precision: 7, scale: 6, null: false # 0..1 from the top edge

      t.timestamps
    end

    add_index :submission_annotations, [:task_id, :pdf_uploaded_at]
  end
end
