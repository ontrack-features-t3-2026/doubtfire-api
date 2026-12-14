# frozen_string_literal: true

# A tutor's mark on a page of a student's submission PDF: a numbered pin, a text
# highlight or a freehand drawing, with an optional comment. Annotations are kept
# here rather than written into the PDF, so the student's file is never changed.
class TaskAnnotation < ApplicationRecord
  KINDS = %w[pin highlight drawing].freeze
  MAX_COMMENT_LENGTH = 2000
  MAX_EDITOR_DATA_BYTES = 200_000

  belongs_to :task, optional: false
  belongs_to :user, optional: false

  serialize :editor_data, coder: JSON

  validates :kind, inclusion: { in: KINDS }
  validates :page, numericality: { only_integer: true, greater_than: 0 }
  validates :x, :y, :width, :height, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 }
  validates :comment, length: { maximum: MAX_COMMENT_LENGTH }
  validate :editor_data_size

  # Annotations made on the PDF the task has now. Older ones belong to an
  # earlier upload, so their positions no longer match the document.
  scope :for_upload, ->(uploaded_at) { where(submission_uploaded_at: uploaded_at) }

  def editable_by?(user)
    return true if user_id == user.id

    task.unit.role_for(user) == Role.convenor || user.has_admin_capability?
  end

  private

  def editor_data_size
    return if editor_data.nil?

    errors.add(:editor_data, 'is too large') if editor_data.to_json.bytesize > MAX_EDITOR_DATA_BYTES
  end
end
