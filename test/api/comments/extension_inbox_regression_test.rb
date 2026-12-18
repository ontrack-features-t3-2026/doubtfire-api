# frozen_string_literal: true

require 'test_helper'

class ExtensionInboxRegressionTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include ActiveSupport::Testing::TimeHelpers
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def test_extension_waits_for_submission_without_hiding_other_inbox_reasons
    travel_to Time.zone.local(2026, 12, 14, 12) do
      unit = FactoryBot.create(
        :unit, student_count: 1, task_count: 0,
               unenrolled_student_count: 0, part_enrolled_student_count: 0,
               inactive_student_count: 0, auto_apply_extension_before_deadline: false
      )
      project = unit.projects.first
      definition = FactoryBot.create(
        :task_definition, unit: unit, target_grade: 0,
                          start_date: Time.current - 1.week, target_date: Time.current - 1.day,
                          due_date: Time.current + 4.weeks, upload_requirements: [], outcome_count: 0
      )
      tutor = unit.main_convenor_user

      add_auth_header_for user: project.student
      post_json "/api/projects/#{project.id}/task_def_id/#{definition.id}/request_extension",
                { weeks_requested: 1, comment: 'Synthetic unsubmitted extension' }
      assert_equal 201, last_response.status, last_response_body.inspect
      task = project.task_for_task_definition(definition)
      assert_nil task.submission_date

      add_auth_header_for user: tutor
      get "/api/units/#{unit.id}/tasks/inbox"
      assert_equal 200, last_response.status
      assert_empty last_response_body, 'An extension alone must not put an unsubmitted task in the inbox'

      get "/api/units/#{unit.id}/task_definitions/#{definition.id}/tasks"
      assert_equal 200, last_response.status
      assert_equal 1, last_response_body.length
      assert last_response_body.first['has_extensions'], 'The request must remain available in Explorer'

      task.update!(task_status: TaskStatus.need_help)
      get "/api/units/#{unit.id}/tasks/inbox"
      assert_equal 200, last_response.status
      assert_equal 1, last_response_body.length, 'Independent help requests must still enter the inbox'
      assert_equal 0, last_response_body.first['has_extensions']

      task.update!(task_status: TaskStatus.not_started, submission_date: Time.current)
      get "/api/units/#{unit.id}/tasks/inbox"
      assert_equal 200, last_response.status
      assert_equal 1, last_response_body.length, 'The unread request must enter the inbox after submission'
      assert last_response_body.first['has_extensions']

      add_auth_header_for user: project.student
      get "/api/units/#{unit.id}/tasks/inbox"
      assert_equal 403, last_response.status

      unit.destroy!
    end
  end
end
