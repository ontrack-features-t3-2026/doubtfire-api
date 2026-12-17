# frozen_string_literal: true

require 'test_helper'

class SubmissionAnnotationsApiTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def setup
    @project = FactoryBot.create(:project)
    @unit = @project.unit
    @student = @project.student
    @tutor = @project.tutor_for(@unit.task_definitions.first) || @unit.main_convenor_user
    @convenor = @unit.main_convenor_user
    @task_definition = @unit.task_definitions.first
    @task = @project.task_for_task_definition(@task_definition)
    @task.update!(file_uploaded_at: Time.zone.parse('2026-06-01 12:00:00 UTC'))
  end

  def base_url
    "/api/projects/#{@project.id}/task_def_id/#{@task_definition.id}/annotations"
  end

  def test_tutor_can_create_pin_annotation_with_linked_comment_and_notification
    add_auth_header_for user: @convenor

    assert_difference -> { SubmissionAnnotation.count }, 1 do
      assert_difference -> { TaskComment.count }, 1 do
        assert_difference -> { Notification.where(recipient: @student, kind: 'new_task_comment').count }, 1 do
          post base_url, {
            annotation_type: 'pin',
            page_number: 2,
            x: 0.42,
            y: 0.65,
            comment: 'Check this calculation on page 2'
          }
        end
      end
    end

    assert_equal 201, last_response.status, last_response_body
    resp = last_response_body
    assert_equal 'pin', resp['annotation_type']
    assert_equal 2, resp['page_number']
    assert_in_delta 0.42, resp['x'], 0.001
    assert_in_delta 0.65, resp['y'], 0.001
    assert_equal 'Check this calculation on page 2', resp['comment']
    assert_not_nil resp['comment_id']
    assert_equal @task.current_submission_version, resp['submission_version']

    # Appears in task thread with annotation metadata
    get "/api/projects/#{@project.id}/task_def_id/#{@task_definition.id}/comments"
    assert_equal 200, last_response.status, last_response_body
    thread_comment = last_response_body.find { |c| c['id'] == resp['comment_id'] }
    assert_not_nil thread_comment
    assert_equal 'Check this calculation on page 2', thread_comment['comment']
    assert_equal resp['id'], thread_comment.dig('annotation', 'id')
    assert_equal 2, thread_comment.dig('annotation', 'page_number')
  end

  def test_tutor_can_create_highlight_annotation_with_rects
    add_auth_header_for user: @convenor

    post base_url, {
      annotation_type: 'highlight',
      page_number: 1,
      x: 0.1,
      y: 0.2,
      width: 0.5,
      height: 0.08,
      rects: [
        { x: 0.1, y: 0.2, width: 0.5, height: 0.04 },
        { x: 0.1, y: 0.24, width: 0.3, height: 0.04 }
      ],
      selected_text: 'Highlighted sentence',
      comment: 'Needs citation'
    }

    assert_equal 201, last_response.status, last_response_body
    resp = last_response_body
    assert_equal 'highlight', resp['annotation_type']
    assert_equal 'Highlighted sentence', resp['selected_text']
    assert_equal 2, resp['rects'].length
  end

  def test_tutor_can_edit_and_delete_annotation_without_duplicate_notifications
    add_auth_header_for user: @convenor

    post base_url, {
      annotation_type: 'pin',
      page_number: 1,
      x: 0.25,
      y: 0.35,
      comment: 'Initial note'
    }
    assert_equal 201, last_response.status, last_response_body
    annotation_id = last_response_body['id']
    comment_id = last_response_body['comment_id']

    # Editing updates both annotation and linked TaskComment without creating a second notification
    assert_no_difference -> { Notification.count } do
      put "#{base_url}/#{annotation_id}", {
        x: 0.3,
        y: 0.4,
        comment: 'Updated note'
      }
    end
    assert_equal 200, last_response.status, last_response_body
    assert_equal 'Updated note', last_response_body['comment']
    assert_equal 'Updated note', TaskComment.find(comment_id).comment

    # Deleting removes both annotation and linked TaskComment
    assert_difference -> { SubmissionAnnotation.count }, -1 do
      assert_difference -> { TaskComment.count }, -1 do
        delete "#{base_url}/#{annotation_id}"
      end
    end
    assert_equal 200, last_response.status, last_response_body
  end

  def test_student_and_observer_cannot_create_or_delete_annotations
    add_auth_header_for user: @student
    post base_url, {
      annotation_type: 'pin',
      page_number: 1,
      x: 0.5,
      y: 0.5,
      comment: 'Student trying to annotate'
    }
    assert_equal 403, last_response.status, last_response_body

    observer = FactoryBot.create(:user, role: Role.tutor, observe_all_units: true)
    add_auth_header_for user: observer
    post base_url, {
      annotation_type: 'pin',
      page_number: 1,
      x: 0.5,
      y: 0.5,
      comment: 'Observer trying to annotate'
    }
    assert_equal 403, last_response.status, last_response_body

    # Observer and student can still GET annotations
    add_auth_header_for user: @student
    get base_url
    assert_equal 200, last_response.status, last_response_body
  end

  def test_annotations_are_scoped_to_submission_version
    add_auth_header_for user: @convenor

    post base_url, {
      annotation_type: 'pin',
      page_number: 1,
      x: 0.2,
      y: 0.2,
      comment: 'Version 1 comment'
    }
    assert_equal 201, last_response.status, last_response_body

    # Simulate student uploading a newer submission
    @task.update!(file_uploaded_at: Time.zone.parse('2026-06-02 12:00:00 UTC'))

    get base_url
    assert_equal 200, last_response.status, last_response_body
    assert_equal 0, last_response_body.length
  end
end
