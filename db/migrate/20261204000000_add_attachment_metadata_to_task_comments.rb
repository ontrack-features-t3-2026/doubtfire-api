# frozen_string_literal: true

class AddAttachmentMetadataToTaskComments < ActiveRecord::Migration[8.0]
  def change
    add_column :task_comments, :attachment_original_filename, :string
    add_column :task_comments, :attachment_content_type, :string
    add_column :task_comments, :attachment_byte_size, :bigint
  end
end
