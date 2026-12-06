require 'test_helper'

class TaskSheetVersionTest < ActiveSupport::TestCase
  def setup
    super
    @unit = FactoryBot.create(:unit, student_count: 2, task_count: 1)
    @task_definition = @unit.task_definitions.first
    @convenor = @unit.main_convenor_user
  end

  def teardown
    @unit.destroy
    super
  end

  # add_task_sheet moves the file it is given, so hand it a copy
  def copy_of(name)
    path = Rails.root.join('tmp', "task-sheet-#{SecureRandom.hex(4)}.pdf").to_s
    FileUtils.cp(Rails.root.join('test_files/submissions', name), path)
    path
  end

  def test_the_first_upload_is_version_one
    version = @task_definition.add_task_sheet(copy_of('1.2P.pdf'), uploaded_by: @convenor)

    assert_equal 1, version.version
    assert_equal @convenor, version.uploaded_by
    assert version.current?
  end

  def test_replacing_a_sheet_keeps_the_old_version_with_its_note
    @task_definition.add_task_sheet(copy_of('1.2P.pdf'), uploaded_by: @convenor)
    @task_definition.add_task_sheet(copy_of('valid.pdf'), uploaded_by: @convenor, note: 'Fixed the due date on page 2')

    old_version, new_version = @task_definition.task_sheet_versions.order(:version).to_a
    assert_equal 2, new_version.version
    assert_equal 'Fixed the due date on page 2', new_version.note
    assert new_version.current?
    assert_not old_version.current?

    assert_equal File.size(Rails.root.join('test_files/submissions/1.2P.pdf')), File.size(old_version.file_path)
    assert_equal File.size(Rails.root.join('test_files/submissions/valid.pdf')), File.size(new_version.file_path)
  end

  def test_replacing_a_sheet_does_not_notify_students
    @task_definition.add_task_sheet(copy_of('1.2P.pdf'), uploaded_by: @convenor)

    assert_no_difference -> { Notification.count } do
      @task_definition.add_task_sheet(copy_of('valid.pdf'), uploaded_by: @convenor, note: 'New rubric')
    end
  end

  def test_a_sheet_uploaded_before_the_change_log_becomes_version_one
    FileUtils.cp(Rails.root.join('test_files/submissions/1.2P.pdf'), @task_definition.task_sheet)
    assert_empty @task_definition.task_sheet_versions

    @task_definition.add_task_sheet(copy_of('valid.pdf'), uploaded_by: @convenor, note: 'Clarified question 3')

    assert_equal [1, 2], @task_definition.task_sheet_versions.order(:version).pluck(:version)
    assert File.exist?(@task_definition.task_sheet_versions.find_by(version: 1).archive_path)
  end

  def test_the_note_must_be_one_short_line_and_a_bad_note_changes_nothing
    @task_definition.add_task_sheet(copy_of('1.2P.pdf'), uploaded_by: @convenor)
    original_size = File.size(@task_definition.task_sheet)

    assert_raises(ArgumentError) do
      @task_definition.add_task_sheet(copy_of('valid.pdf'), note: "Line one\nLine two")
    end
    assert_raises(ArgumentError) do
      @task_definition.add_task_sheet(copy_of('valid.pdf'), note: 'x' * 201)
    end

    assert_equal 1, @task_definition.task_sheet_versions.count
    assert_equal original_size, File.size(@task_definition.task_sheet)
  end

  def test_removing_the_sheet_keeps_its_history
    @task_definition.add_task_sheet(copy_of('1.2P.pdf'), uploaded_by: @convenor)
    @task_definition.remove_task_sheet

    version = @task_definition.task_sheet_versions.first
    assert_not version.current?
    assert File.exist?(version.file_path)
  end

  def test_a_zip_upload_records_a_version_for_each_task_sheet
    unit = FactoryBot.create(:unit, code: 'COS10001', with_students: false, task_count: 0, tutorials: 0, outcome_count: 0, staff_count: 0, campus_count: 0, teaching_period: TeachingPeriod.find(3))
    unit.import_tasks_from_csv File.open(Rails.root.join('test_files', 'COS10001-Tasks.csv'))
    zip = Rails.root.join('test_files', 'COS10001-Tasks.zip')

    unit.import_task_files_from_zip zip, uploaded_by: unit.main_convenor_user
    unit.import_task_files_from_zip zip, uploaded_by: unit.main_convenor_user

    td = unit.task_definitions.find_by(abbreviation: 'T1')
    assert_equal [1, 2], td.task_sheet_versions.order(:version).pluck(:version)
    assert_equal unit.main_convenor_user, td.task_sheet_versions.find_by(version: 2).uploaded_by
    assert File.exist?(td.task_sheet_versions.find_by(version: 1).archive_path)
    assert PDF::Reader.new(td.task_sheet).pages[0].text.include?('Task sheet for task T1!')
  ensure
    unit&.destroy
  end
end
