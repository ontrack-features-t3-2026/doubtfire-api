module Entities
  class SubmissionAnnotationEntity < Grape::Entity
    expose :id
    expose :task_id
    expose :pdf_uploaded_at
    expose :page
    expose :x do |annotation, _options|
      annotation.x.to_f
    end
    expose :y do |annotation, _options|
      annotation.y.to_f
    end

    expose :author do |annotation, _options|
      { id: annotation.user_id, name: annotation.user&.name }
    end

    expose :task_comment_id
    expose :comment do |annotation, _options|
      annotation.task_comment&.comment
    end

    expose :current do |annotation, _options|
      annotation.on_current_pdf?
    end

    expose :created_at
    expose :updated_at
  end
end
