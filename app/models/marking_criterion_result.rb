# The level a tutor gave one student's task for one marking criterion.
# There is one current result per task and criterion: re-rating updates it.
class MarkingCriterionResult < ApplicationRecord
  # Placeholder levels until the team agrees the final wording. Stored as integers,
  # so the labels can be renamed later without a migration.
  enum :level, { needs_improvement: 0, satisfactory: 1, good: 2, excellent: 3 }, validate: true

  belongs_to :task, optional: false
  belongs_to :marking_criterion, optional: false, inverse_of: :marking_criterion_results
  belongs_to :assessor, class_name: 'User', optional: true

  validates :marking_criterion_id, uniqueness: { scope: :task_id }
  validate :criterion_belongs_to_task_definition

  private

  def criterion_belongs_to_task_definition
    return if task.nil? || marking_criterion.nil?
    return if marking_criterion.task_definition_id == task.task_definition_id

    errors.add(:marking_criterion, 'does not belong to this task')
  end
end
