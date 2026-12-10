module Entities
  # One rating with enough context to summarise a student's ratings across a unit:
  # which task and criterion it was for, and the level given.
  class MarkingCriterionRatingEntity < Grape::Entity
    expose :task_definition_id do |result, _options|
      result.marking_criterion.task_definition_id
    end
    expose :task_abbreviation do |result, _options|
      result.marking_criterion.task_definition.abbreviation
    end
    expose :marking_criterion_id
    expose :criterion_title do |result, _options|
      result.marking_criterion.title
    end
    expose :level
    expose :updated_at
  end
end
