module Entities
  class MarkingCriterionEntity < Grape::Entity
    expose :id
    expose :task_definition_id
    expose :title
    expose :description
    expose :position
  end
end
