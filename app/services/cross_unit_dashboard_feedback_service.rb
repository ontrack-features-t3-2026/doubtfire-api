# frozen_string_literal: true

class CrossUnitDashboardFeedbackService
  FEEDBACK_TYPES = %w[text audio image pdf discussion].freeze

  def self.call(project)
    task_rows = project.tasks.pluck(:id, :group_submission_id)

    task_ids = task_rows.map(&:first)
    group_ids = task_rows.map(&:last).compact.uniq

    visible_tasks = Task.where(id: task_ids)

    if group_ids.any?
      visible_tasks = visible_tasks.or(
        Task.where(group_submission_id: group_ids)
      )
    end

    feedback_rows = TaskComment
                    .joins(:task)
                    .where(task_id: visible_tasks.select(:id))
                    .where(user_id: project.unit.staff.select(:user_id))
                    .where.not(user_id: project.user_id)
                    .where(content_type: FEEDBACK_TYPES)
                    .where.not("COALESCE(comment, '') LIKE ?", '**Automated Message:%')
                    .distinct
                    .pluck('tasks.id', 'tasks.group_submission_id')

    feedback_task_ids = feedback_rows.map(&:first).to_set
    feedback_group_ids = feedback_rows.map(&:last).compact.to_set

    task_rows.to_h do |task_id, group_id|
      [
        task_id,
        feedback_task_ids.include?(task_id) ||
          feedback_group_ids.include?(group_id)
      ]
    end
  end
end
