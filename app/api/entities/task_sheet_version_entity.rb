module Entities
  class TaskSheetVersionEntity < Grape::Entity
    expose :version
    expose :note
    expose :created_at, as: :uploaded_at
    expose :uploaded_by do |version, _options|
      { id: version.uploaded_by_id, name: version.uploaded_by&.name } if version.uploaded_by_id.present?
    end
    expose :current do |version, _options|
      version.current?
    end
    expose :has_file do |version, _options|
      version.file_path.present?
    end
  end
end
