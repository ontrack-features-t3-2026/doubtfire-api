module Entities
  class CrossUnitDashboardUnitEntity < Minimal::MinimalUnitEntity
    expose :allow_flexible_dates

    expose :ordered_task_definitions,
           as: :task_definitions,
           using: TaskDefinitionEntity
  end
end
