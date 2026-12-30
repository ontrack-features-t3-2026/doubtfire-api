# frozen_string_literal: true

require 'test_helper'

class ExtensionHistoryRegressionTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include ActiveSupport::Testing::TimeHelpers
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def test_previous_request_count_is_student_specific_unit_scoped_and_historical
    travel_to Time.zone.local(2026, 12, 14, 12) do
      unit = FactoryBot.create(
        :unit, student_count: 2, task_count: 0,
               unenrolled_student_count: 0, part_enrolled_student_count: 0,
               inactive_student_count: 0, auto_apply_extension_before_deadline: false
      )
      project, other_student = unit.projects.order(:id).to_a
      first_task = definition_for(unit)
      second_task = definition_for(unit)

      first = request_extension(project, first_task)
      assert_equal 0, first['previous_request_count'],
                   'The first request must report zero previous student requests'

      request_extension(other_student, first_task)
      request_extension(project, second_task, user: unit.main_convenor_user)

      other_unit = FactoryBot.create(:unit, with_students: false, task_count: 0,
                                            auto_apply_extension_before_deadline: false)
      other_enrolment = other_unit.enrol_student(project.student, project.campus)
      request_extension(other_enrolment, definition_for(other_unit))

      second = request_extension(project, second_task)
      assert_equal 1, second['previous_request_count'],
                   'Other students, other units and staff grants must not increase the count'

      add_auth_header_for user: other_student.student
      post_json "/api/projects/#{project.id}/task_def_id/#{first_task.id}/request_extension",
                { weeks_requested: 1, comment: 'Unauthorised synthetic request' }
      assert_equal 403, last_response.status, last_response_body.inspect

      third = request_extension(project, first_task)
      assert_equal 2, third['previous_request_count'],
                   'The current request must be excluded from its previous-request count'

      add_auth_header_for user: unit.main_convenor_user
      get "/api/projects/#{project.id}/task_def_id/#{first_task.id}/comments"
      assert_equal 200, last_response.status, last_response_body.inspect
      original = last_response_body.find { |comment| comment['id'] == first['id'] }
      assert_not_nil original
      assert_equal 0, original['previous_request_count'],
                   'Later requests must not change the history displayed on an older request'

      other_unit.destroy!
      unit.destroy!
    end
  end

  def test_previous_granted_count_counts_only_earlier_granted_requests
    travel_to Time.zone.local(2026, 12, 14, 12) do
      unit = FactoryBot.create(
        :unit, student_count: 1, task_count: 0,
               unenrolled_student_count: 0, part_enrolled_student_count: 0,
               inactive_student_count: 0, auto_apply_extension_before_deadline: false
      )
      project = unit.projects.first
      first_task = definition_for(unit)
      second_task = definition_for(unit)

      first = request_extension(project, first_task)
      assert_equal 0, first['previous_granted_count'], 'Nothing has been granted before the first request'

      assess_extension(project, first_task, first, granted: true, user: unit.main_convenor_user)

      second = request_extension(project, second_task)
      assert_equal 1, second['previous_request_count']
      assert_equal 1, second['previous_granted_count'], 'The granted first request must be counted'

      assess_extension(project, second_task, second, granted: false, user: unit.main_convenor_user)

      third = request_extension(project, first_task)
      assert_equal 2, third['previous_request_count']
      assert_equal 1, third['previous_granted_count'], 'A denied request must not be counted as granted'

      add_auth_header_for user: unit.main_convenor_user
      get "/api/projects/#{project.id}/task_def_id/#{first_task.id}/comments"
      assert_equal 200, last_response.status, last_response_body.inspect
      original = last_response_body.find { |comment| comment['id'] == first['id'] }
      assert_equal 0, original['previous_granted_count'],
                   'Granting a request must not change the history shown on that same request'

      unit.destroy!
    end
  end

  private

  def assess_extension(project, definition, comment, granted:, user:)
    add_auth_header_for user: user
    put_json "/api/projects/#{project.id}/task_def_id/#{definition.id}/assess_extension/#{comment['id']}",
             { granted: granted }
    assert_equal 200, last_response.status, last_response_body.inspect
  end

  def definition_for(unit)
    FactoryBot.create(
      :task_definition, unit: unit, target_grade: 0,
                        start_date: Time.current - 1.week, target_date: Time.current + 1.day,
                        due_date: Time.current + 6.weeks, upload_requirements: [], outcome_count: 0
    )
  end

  def request_extension(project, definition, user: project.student)
    add_auth_header_for user: user
    post_json "/api/projects/#{project.id}/task_def_id/#{definition.id}/request_extension",
              { weeks_requested: 1, comment: 'Synthetic extension history regression test' }
    assert_equal 201, last_response.status, last_response_body.inspect
    last_response_body
  end
end
