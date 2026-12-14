module Entities
  class TaskAnnotationEntity < Grape::Entity
    expose :id
    expose :task_id
    expose :kind
    expose :page
    expose :x
    expose :y
    expose :width
    expose :height
    expose :comment
    expose :editor_data
    expose :submission_uploaded_at
    expose :created_at
    expose :updated_at

    expose :author_id do |annotation, _options|
      annotation.user_id
    end

    expose :author_name do |annotation, _options|
      annotation.user.name
    end

    expose :can_edit do |annotation, options|
      annotation.editable_by?(options[:user])
    end
  end
end
