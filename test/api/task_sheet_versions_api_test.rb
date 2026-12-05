require 'test_helper'

class TaskSheetVersionsApiTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper
  include TestHelpers::TestFileHelper

  def app
    Rails.application
  end

  def setup
    super
    @unit = FactoryBot.create(:unit, student_count: 1, task_count: 1)
    @task_definition = @unit.task_definitions.first
    @convenor = @unit.main_convenor_user
    @student = @unit.active_projects.first.student
  end

  def teardown
    @unit.destroy
    super
  end

  def base
    "/api/units/#{@unit.id}/task_definitions/#{@task_definition.id}"
  end

  def upload_sheet(name, note: nil)
    add_auth_header_for(user: @convenor)
    data = { file: upload_file("test_files/submissions/#{name}", 'application/pdf') }
    data[:change_note] = note if note
    post "#{base}/task_sheet", data
  end

  def test_convenor_replaces_a_sheet_with_a_note_and_students_see_the_history
    upload_sheet('1.2P.pdf')
    assert_equal 201, last_response.status, last_response.body
    upload_sheet('valid.pdf', note: 'Fixed the due date on page 2')
    assert_equal 201, last_response.status, last_response.body

    add_auth_header_for(user: @student)
    get "#{base}/task_sheet_versions"

    assert_equal 200, last_response.status
    versions = last_response_body
    assert_equal [2, 1], versions.map { |v| v['version'] }
    assert_equal 'Fixed the due date on page 2', versions.first['note']
    assert versions.first['current']
    assert_not versions.last['current']
    assert versions.all? { |v| v['has_file'] }
    assert_equal @convenor.id, versions.first['uploaded_by']['id']
  end

  def test_the_previous_version_is_a_click_away
    upload_sheet('1.2P.pdf')
    upload_sheet('valid.pdf', note: 'New version')

    add_auth_header_for(user: @student)
    get "#{base}/task_sheet_versions/1"

    assert_equal 200, last_response.status
    assert_equal 'application/pdf', last_response.content_type
    assert_equal File.size(Rails.root.join('test_files/submissions/1.2P.pdf')), last_response.body.bytesize
  end

  def test_task_definition_shows_updated_date_and_note
    upload_sheet('1.2P.pdf')
    upload_sheet('valid.pdf', note: 'Clarified question 3')

    td = @task_definition.reload
    entity = Entities::TaskDefinitionEntity.represent(td).as_json

    assert_equal 'Clarified question 3', entity[:task_sheet_update_note]
    assert_not_nil entity[:task_sheet_updated_at]
  end

  def test_students_cannot_upload_task_sheets
    add_auth_header_for(user: @student)
    post "#{base}/task_sheet", { file: upload_file('test_files/submissions/1.2P.pdf', 'application/pdf'), change_note: 'Sneaky' }

    assert_equal 403, last_response.status
    assert_empty @task_definition.task_sheet_versions
  end

  def test_a_multi_line_note_is_rejected
    upload_sheet('1.2P.pdf')
    upload_sheet('valid.pdf', note: "Line one\nLine two")

    assert_equal 400, last_response.status
    assert_equal 1, @task_definition.task_sheet_versions.count
  end
end
