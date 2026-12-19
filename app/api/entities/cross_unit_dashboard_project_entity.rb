module Entities
  class CrossUnitDashboardProjectEntity < Grape::Entity
    expose :id
    expose :user_id
    expose :campus_id
    expose :target_grade
    expose :spec_con_days

    expose :unit, using: CrossUnitDashboardUnitEntity

    expose :tasks, using: CrossUnitDashboardTaskEntity do |project, options|
      feedback = CrossUnitDashboardFeedbackService.call(project)

      project.task_details_for_shallow_serializer(options[:user]).map do |task|
        task.merge(has_feedback: feedback[task[:id]])
      end
    end
  end
end
