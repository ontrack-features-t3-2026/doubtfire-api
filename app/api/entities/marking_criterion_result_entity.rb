module Entities
  class MarkingCriterionResultEntity < Grape::Entity
    expose :marking_criterion_id
    expose :level
    expose :assessor_id
    expose :updated_at
  end
end
