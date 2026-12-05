require 'test_helper'

class SubmissionAnnotationsApiTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def setup
    super
    @unit = FactoryBot.create(:unit, student_count: 1, task_count: 1)
    @project = @unit.active_projects.first
    @task_definition = @unit.task_definitions.first
    @task = @project.task_for_task_definition(@task_definition)
    @convenor = @unit.main_convenor_user
    @student = @project.student

    submit_pdf(2.days.ago)
  end

  def teardown
    @unit.destroy
    super
  end

  def submit_pdf(at)
    @task.update!(file_uploaded_at: at.change(usec: 0), task_status: TaskStatus.ready_for_feedback)
    FileUtils.mkdir_p(File.dirname(@task.final_pdf_path))
    FileUtils.cp(Rails.root.join('test_files/submissions/1.2P.pdf'), @task.final_pdf_path)
  end

  def path(id = nil)
    base = "/api/projects/#{@project.id}/task_def_id/#{@task_definition.id}/submission_annotations"
    id ? "#{base}/#{id}" : base
  end

  def place_pin(comment: 'Check this paragraph', page: 2, x: 0.25, y: 0.75)
    add_auth_header_for(user: @convenor)
    post_json path, { page: page, x: x, y: y, comment: comment }
  end

  def test_staff_can_place_a_pin_linked_to_a_new_comment
    place_pin

    assert_equal 201, last_response.status, last_response_body
    pin = last_response_body
    assert_equal 2, pin['page']
    assert_in_delta 0.25, pin['x']
    assert_in_delta 0.75, pin['y']
    assert_equal @convenor.id, pin['author']['id']
    assert_equal 'Check this paragraph', pin['comment']
    assert pin['current']

    comment = @task.comments.find(pin['task_comment_id'])
    assert_equal @convenor, comment.user
  end

  def test_the_student_can_read_pins_but_cannot_place_them
    place_pin

    add_auth_header_for(user: @student)
    get path
    assert_equal 200, last_response.status
    assert_equal 1, last_response_body.length

    post_json path, { page: 1, x: 0.5, y: 0.5, comment: 'Can I do this?' }
    assert_equal 403, last_response.status
  end

  def test_a_student_in_another_project_cannot_read_pins
    place_pin
    outsider = FactoryBot.create(:user, :student)

    add_auth_header_for(user: outsider)
    get path

    assert_equal 403, last_response.status
  end

  def test_a_resubmission_starts_a_clean_page_and_old_pins_stay_with_the_old_pdf
    place_pin
    old_pin = last_response_body

    submit_pdf(Time.zone.now)

    add_auth_header_for(user: @convenor)
    get path
    assert_equal 200, last_response.status
    assert_empty last_response_body

    get path, { version: 'all' }
    assert_equal [old_pin['id']], last_response_body.map { |pin| pin['id'] }
    assert_not last_response_body.first['current']

    get path, { version: old_pin['pdf_uploaded_at'] }
    assert_equal [old_pin['id']], last_response_body.map { |pin| pin['id'] }
  end

  def test_pins_on_an_earlier_submission_cannot_be_moved_or_deleted
    place_pin
    pin_id = last_response_body['id']
    submit_pdf(Time.zone.now)

    add_auth_header_for(user: @convenor)
    put_json path(pin_id), { page: 1 }
    assert_equal 403, last_response.status

    delete path(pin_id)
    assert_equal 403, last_response.status
    assert SubmissionAnnotation.exists?(pin_id)
  end

  def test_only_the_author_can_move_or_delete_a_pin
    place_pin
    pin_id = last_response_body['id']

    tutor = FactoryBot.create(:user, :tutor)
    @unit.employ_staff(tutor, Role.tutor)
    add_auth_header_for(user: tutor)

    put_json path(pin_id), { x: 0.1 }
    assert_equal 403, last_response.status

    add_auth_header_for(user: @convenor)
    put_json path(pin_id), { page: 3, x: 0.1 }
    assert_equal 200, last_response.status
    assert_equal 3, last_response_body['page']
    assert_in_delta 0.1, last_response_body['x']

    delete path(pin_id)
    assert_equal 200, last_response.status
    assert_not SubmissionAnnotation.exists?(pin_id)
  end

  def test_a_pin_must_be_on_the_page
    place_pin(x: 1.5)
    assert_equal 400, last_response.status

    place_pin(page: 0, comment: 'Another comment')
    assert_equal 400, last_response.status
  end

  def test_cannot_annotate_when_nothing_has_been_submitted
    FileUtils.rm_f(@task.final_pdf_path)
    @task.update!(file_uploaded_at: nil)

    place_pin

    assert_equal 403, last_response.status
  end
end
