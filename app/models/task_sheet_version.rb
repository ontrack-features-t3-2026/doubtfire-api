# frozen_string_literal: true

# One upload of a task sheet.
#
# The newest version of a task definition is its current task sheet, which
# stays at TaskDefinition#task_sheet. When a newer sheet is uploaded, the
# previous file is copied to this version's archive_path so teaching staff
# can still open it. Students never see the history.
class TaskSheetVersion < ApplicationRecord
  NOTE_MAX_LENGTH = 200

  belongs_to :task_definition, optional: false
  belongs_to :uploaded_by, class_name: 'User', optional: true

  validates :version, presence: true, numericality: { only_integer: true, greater_than: 0 },
                      uniqueness: { scope: :task_definition_id }
  validates :note, length: { maximum: NOTE_MAX_LENGTH }, allow_blank: true
  validate :note_is_one_line

  scope :newest_first, -> { order(version: :desc) }

  def self.archive_dir_for(task_definition, create: false)
    dir = File.join(FileHelper.task_file_dir_for_unit(task_definition.unit, create), 'TaskSheetVersions', task_definition.id.to_s)
    FileUtils.mkdir_p(dir) if create
    dir
  end

  def archive_path
    File.join(self.class.archive_dir_for(task_definition), "v#{version}.pdf")
  end

  def current?
    task_definition.task_sheet_versions.maximum(:version) == version && task_definition.has_task_sheet?
  end

  # The file for this version: the live task sheet for the current version,
  # otherwise the archived copy.
  def file_path
    return task_definition.task_sheet(false) if current?

    archive_path if File.exist?(archive_path)
  end

  def archive!(source_path)
    return unless File.exist?(source_path)

    self.class.archive_dir_for(task_definition, create: true)
    FileUtils.cp(source_path, archive_path)
  end

  private

  def note_is_one_line
    return if note.blank?

    errors.add(:note, 'must be a single line') if note.match?(/[\r\n]/)
  end
end
