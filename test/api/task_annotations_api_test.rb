require 'test_helper'

class TaskAnnotationsApiTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def setup
    @unit = FactoryBot.create(:unit, with_students: false, task_count: 1)
    @student = FactoryBot.create(:user, :student)
    @project = @unit.enrol_student(@student, nil)
    @tutor = FactoryBot.create(:user, :tutor)
    @other_tutor = FactoryBot.create(:user, :tutor)
    @unit.employ_staff(@tutor, Role.tutor)
    @unit.employ_staff(@other_tutor, Role.tutor)
    @convenor = @unit.main_convenor_user
    @task_definition = @unit.task_definitions.first
    @task = @project.task_for_task_definition(@task_definition)
    @task.update!(task_status: TaskStatus.ready_for_feedback, file_uploaded_at: Time.zone.now.change(usec: 0))
    give_task_a_pdf(@task)
  end

  def teardown
    FileUtils.rm_f(@task.final_pdf_path) if @task&.final_pdf_path
    @unit&.destroy
  end

  def give_task_a_pdf(task)
    path = task.final_pdf_path
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, '%PDF-1.4 test')
  end

  def url(suffix = '')
    "/api/projects/#{@project.id}/task_def_id/#{@task_definition.id}/annotations#{suffix}"
  end

  def pin(page: 1, comment: 'Check this line')
    { kind: 'pin', page: page, x: 0.25, y: 0.5, comment: comment }
  end

  def test_tutor_can_add_annotations_and_student_is_told
    add_auth_header_for(user: @tutor)
    highlight = { kind: 'highlight', page: 2, x: 0.1, y: 0.2, width: 0.3, height: 0.02,
                  comment: 'Wrong formula', editor_data: { annotationType: 9, color: [255, 255, 0] } }

    post_json url, { annotations: [pin, highlight] }

    assert_equal 201, last_response.status, last_response.body
    json = JSON.parse(last_response.body)
    assert_equal 2, json.length
    assert_equal %w[pin highlight], json.map { |a| a['kind'] }
    assert_equal @tutor.name, json.first['author_name']
    assert json.first['can_edit']
    assert_equal 9, json.last['editor_data']['annotationType']

    comment = @task.comments.where(type: 'TaskAnnotationComment').last
    assert_not_nil comment
    assert_equal 'annotation', comment.content_type
    assert_equal @student, comment.recipient
    assert_match(/Added 2 annotations/, comment.comment)
  end

  def test_student_can_read_but_not_annotate
    @task.annotations.create!(user: @tutor, submission_uploaded_at: @task.file_uploaded_at, kind: 'pin', page: 1, x: 0.5, y: 0.5)

    add_auth_header_for(user: @student)
    get url
    assert_equal 200, last_response.status
    json = JSON.parse(last_response.body)
    assert_equal 1, json.length
    assert_not json.first['can_edit']

    post_json url, { annotations: [pin] }
    assert_equal 403, last_response.status

    delete_json url("/#{@task.annotations.first.id}")
    assert_equal 403, last_response.status
  end

  def test_other_student_cannot_read
    other = FactoryBot.create(:user, :student)
    @unit.enrol_student(other, nil)

    add_auth_header_for(user: other)
    get url
    assert_equal 403, last_response.status
  end

  def test_annotations_from_an_older_upload_are_hidden
    @task.annotations.create!(user: @tutor, submission_uploaded_at: 2.days.ago, kind: 'pin', page: 1, x: 0.5, y: 0.5)
    current = @task.annotations.create!(user: @tutor, submission_uploaded_at: @task.file_uploaded_at, kind: 'pin', page: 1, x: 0.1, y: 0.1)

    add_auth_header_for(user: @student)
    get url

    assert_equal [current.id], JSON.parse(last_response.body).map { |a| a['id'] }
  end

  def test_tutor_can_edit_and_delete_only_their_own
    mine = @task.annotations.create!(user: @tutor, submission_uploaded_at: @task.file_uploaded_at, kind: 'pin', page: 1, x: 0.5, y: 0.5)
    theirs = @task.annotations.create!(user: @other_tutor, submission_uploaded_at: @task.file_uploaded_at, kind: 'pin', page: 1, x: 0.2, y: 0.2)

    add_auth_header_for(user: @tutor)

    put_json url("/#{mine.id}"), { comment: 'Updated note', x: 0.6 }
    assert_equal 200, last_response.status, last_response.body
    assert_equal 'Updated note', mine.reload.comment
    assert_in_delta 0.6, mine.x

    put_json url("/#{theirs.id}"), { comment: 'Not mine' }
    assert_equal 403, last_response.status

    delete_json url("/#{theirs.id}")
    assert_equal 403, last_response.status

    delete_json url("/#{mine.id}")
    assert_equal 200, last_response.status
    assert_not TaskAnnotation.exists?(mine.id)
  end

  def test_convenor_can_delete_any_annotation
    theirs = @task.annotations.create!(user: @tutor, submission_uploaded_at: @task.file_uploaded_at, kind: 'pin', page: 1, x: 0.2, y: 0.2)

    add_auth_header_for(user: @convenor)
    delete_json url("/#{theirs.id}")

    assert_equal 200, last_response.status
    assert_not TaskAnnotation.exists?(theirs.id)
  end

  def test_rejects_positions_off_the_page
    add_auth_header_for(user: @tutor)
    post_json url, { annotations: [{ kind: 'pin', page: 1, x: 1.5, y: 0.5 }] }

    assert_equal 400, last_response.status
    assert_equal 0, @task.annotations.count
    assert_equal 0, @task.comments.where(type: 'TaskAnnotationComment').count
  end

  def test_rejects_unknown_kind_and_empty_list
    add_auth_header_for(user: @tutor)

    post_json url, { annotations: [{ kind: 'stamp', page: 1, x: 0.5, y: 0.5 }] }
    assert_equal 400, last_response.status

    post_json url, { annotations: [] }
    assert_equal 400, last_response.status
  end

  def test_cannot_annotate_without_a_pdf
    FileUtils.rm_f(@task.final_pdf_path)
    add_auth_header_for(user: @tutor)

    post_json url, { annotations: [pin] }
    assert_equal 400, last_response.status
  end
end
