# frozen_string_literal: true

require 'test_helper'

class ExtensionGroupRegressionTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include ActiveSupport::Testing::TimeHelpers
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def test_automatic_group_extension_reaches_every_member_before_submission
    travel_to Time.zone.local(2026, 12, 14, 12) do
      unit = FactoryBot.create(
        :unit,
        student_count: 3,
        unenrolled_student_count: 0,
        part_enrolled_student_count: 0,
        inactive_student_count: 0,
        task_count: 0,
        group_sets: 1,
        groups: [{ gs: 0, students: 3 }],
        auto_apply_extension_before_deadline: true
      )
      group = unit.groups.first
      definition = FactoryBot.create(
        :task_definition,
        unit: unit,
        group_set: group.group_set,
        target_grade: 0,
        start_date: Time.current - 1.week,
        target_date: Time.current - 1.day,
        due_date: Time.current + 4.weeks,
        upload_requirements: [],
        outcome_count: 0
      )
      tasks = group.projects.order(:id).map do |project|
        project.task_for_task_definition(definition)
      end
      requester = tasks.first.project

      assert_equal 3, tasks.length
      tasks.each do |task|
        assert_nil task.group_submission_id
        assert_nil task.submission_date
        assert_equal 0, task.extensions
      end

      add_auth_header_for user: requester.student
      post_json "/api/projects/#{requester.id}/task_def_id/#{definition.id}/request_extension",
                { weeks_requested: 1, comment: 'Synthetic group extension regression test' }

      assert_equal 201, last_response.status, last_response_body.inspect
      assert last_response_body['granted'], last_response_body.inspect
      request_id = last_response_body['id']
      tasks.each do |task|
        assert_equal 1, task.reload.extensions,
                     "The extension did not reach group member project #{task.project_id}"
        assert_nil task.submission_date, 'Requesting an extension must not submit the task'
        assert_nil task.group_submission_id, 'Requesting an extension must not create a submission'
      end

      # Shared group comments must not expose another student's unit history.
      tasks.first.create_submission_and_trigger_state_change(requester.student, true, nil, 'ready_for_feedback')
      add_auth_header_for user: tasks.second.student
      get "/api/projects/#{tasks.second.project_id}/task_def_id/#{definition.id}/comments"
      assert_equal 200, last_response.status, last_response_body.inspect
      shared_request = last_response_body.find { |comment| comment['id'] == request_id }
      assert_not_nil shared_request
      assert_not shared_request.key?('previous_request_count')

      add_auth_header_for user: unit.main_convenor_user
      get "/api/projects/#{requester.id}/task_def_id/#{definition.id}/comments"
      assert_equal 200, last_response.status, last_response_body.inspect
      staff_request = last_response_body.find { |comment| comment['id'] == request_id }
      assert_equal 0, staff_request['previous_request_count']

      unit.destroy!
    end
  end

  def test_manual_group_approval_preserves_longer_allowances_and_excludes_former_members
    travel_to Time.zone.local(2026, 12, 14, 12) do
      unit = FactoryBot.create(
        :unit, student_count: 5, task_count: 0, group_sets: 1,
               groups: [{ gs: 0, students: 5 }], unenrolled_student_count: 0,
               part_enrolled_student_count: 0, inactive_student_count: 0,
               auto_apply_extension_before_deadline: false
      )
      group = unit.groups.first
      definition = FactoryBot.create(
        :task_definition, unit: unit, group_set: group.group_set,
                          target_grade: 0, start_date: Time.current - 1.week,
                          target_date: Time.current - 1.day, due_date: Time.current + 4.weeks,
                          upload_requirements: [], outcome_count: 0
      )
      tasks = group.projects.order(:id).map { |project| project.task_for_task_definition(definition) }
      requester, longer, shorter, former, unenrolled = tasks
      longer.update!(extensions: 3)
      shorter.update!(extensions: 1)
      group.remove_member(former.project)
      unenrolled.project.update!(enrolled: false)

      add_auth_header_for user: requester.student
      post_json "/api/projects/#{requester.project_id}/task_def_id/#{definition.id}/request_extension",
                { weeks_requested: 2, comment: 'Synthetic manual group request' }
      assert_equal 201, last_response.status, last_response_body.inspect
      comment_id = last_response_body['id']
      assert_equal([0, 3, 1, 0, 0], tasks.map { |task| task.reload.extensions })

      path = "/api/projects/#{requester.project_id}/task_def_id/#{definition.id}/assess_extension/#{comment_id}"
      put_json path, { granted: true }
      assert_equal 403, last_response.status, 'A student must not approve their own extension'
      assert_equal([0, 3, 1, 0, 0], tasks.map { |task| task.reload.extensions })

      add_auth_header_for user: unit.main_convenor_user
      put_json path, { granted: true }
      assert_equal 200, last_response.status, last_response_body.inspect
      assert last_response_body['granted']
      assert_equal([2, 3, 2, 0, 0], tasks.map { |task| task.reload.extensions })
      assert(tasks.all? { |task| task.submission_date.nil? && task.group_submission_id.nil? })

      unit.destroy!
    end
  end
end
