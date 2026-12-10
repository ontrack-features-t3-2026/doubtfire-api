# One criterion in a task's rubric, written by the unit's convenor (or an admin).
# Tutors rate each criterion for a student's task when they sign it off as complete.
class MarkingCriterion < ApplicationRecord
  MAX_PER_TASK = 6

  belongs_to :task_definition, optional: false, inverse_of: :marking_criteria
  has_many :marking_criterion_results, dependent: :destroy, inverse_of: :marking_criterion

  validates :title, presence: true, length: { maximum: 255 }
  validates :description, length: { maximum: 1024 }, allow_blank: true
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :within_limit_for_task, on: :create

  private

  def within_limit_for_task
    return if task_definition.nil?
    return if task_definition.marking_criteria.where.not(id: nil).count < MAX_PER_TASK

    errors.add(:base, "A task can have at most #{MAX_PER_TASK} marking criteria")
  end
end
