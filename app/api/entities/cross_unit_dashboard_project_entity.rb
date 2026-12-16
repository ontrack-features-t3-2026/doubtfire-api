module Entities
  class CrossUnitDashboardProjectEntity < Grape::Entity
    expose :id
    expose :user_id
    expose :unit_id
    expose :campus_id
    expose :target_grade
    expose :spec_con_days

    expose :unit, using: CrossUnitDashboardUnitEntity

    expose :tasks, using: TaskEntity do |project, options|
      project.task_details_for_shallow_serializer(options[:user])
    end
  end
end
