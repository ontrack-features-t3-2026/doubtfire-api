# frozen_string_literal: true

# A pin placed on one page of one submitted PDF.
#
# The PDF version is identified by +pdf_uploaded_at+, which is copied from the
# task's +file_uploaded_at+ when the pin is created. When a student resubmits,
# the task gets a new +file_uploaded_at+, so the new PDF starts with no pins
# while the old pins stay with the old PDF version.
class SubmissionAnnotation < ApplicationRecord
  belongs_to :task, optional: false
  belongs_to :user, optional: false # author
  belongs_to :task_comment, optional: true # the linked comment

  validates :pdf_uploaded_at, presence: true
  validates :page, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :x, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 }
  validates :y, presence: true, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 }
  validates :task_comment_id, uniqueness: true, allow_nil: true
  validate :comment_belongs_to_task

  scope :for_pdf_version, ->(uploaded_at) { where(pdf_uploaded_at: uploaded_at) }

  # Pins on the PDF the task currently shows. Empty when there is no submission.
  def self.for_current_pdf(task)
    return none if task.file_uploaded_at.blank?

    where(task: task).for_pdf_version(task.file_uploaded_at)
  end

  # True when this pin is on the PDF the task currently shows.
  def on_current_pdf?
    task.file_uploaded_at.present? && pdf_uploaded_at.to_i == task.file_uploaded_at.to_i
  end

  private

  def comment_belongs_to_task
    return if task_comment.nil? || task.nil?
    return if task_comment.task_id == task_id

    errors.add(:task_comment, 'must belong to the same task')
  end
end
