require 'test_helper'

class FeedbackTurnaroundTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def setup
    @unit = FactoryBot.create(:unit, task_count: 1, student_count: 4, unenrolled_student_count: 0,
                                     part_enrolled_student_count: 0, inactive_student_count: 0)
    @td = @unit.task_definitions.first
    @projects = @unit.projects.where(enrolled: true).order(:id).to_a
    @now = Time.zone.now
  end

  def teardown
    @unit.destroy
  end

  def task_for(index, status:, submitted: nil, assessed: nil)
    task = @projects[index].task_for_task_definition(@td)
    task.update_columns(task_status_id: status.id, submission_date: submitted, assessment_date: assessed)
    task.reload
  end

  def row_for(rows, task)
    tutorial_id = task.project.tutorial_for(@td)&.id
    rows.find { |row| row[:tutorial_id] == tutorial_id }
  end

  def test_counts_waiting_and_assessed_tasks_per_tutorial
    waiting = task_for(0, status: TaskStatus.ready_for_feedback, submitted: @now - 3.days)
    assessed = task_for(1, status: TaskStatus.complete, submitted: @now - 6.days, assessed: @now - 2.days)
    task_for(2, status: TaskStatus.not_started)

    rows = @unit.feedback_turnaround_by_tutorial(now: @now)
    row = row_for(rows, waiting)

    assert_not_nil row, rows.inspect
    assert_equal 1, row[:waiting_count]
    assert_equal waiting.days_awaiting_feedback(@now), row[:longest_waiting_days]
    assert_equal waiting.days_awaiting_feedback(@now).to_f, row[:average_waiting_days]

    assessed_row = row_for(rows, assessed)
    assert_equal 1, assessed_row[:assessed_count]
    assert_equal assessed.days_awaiting_feedback(assessed.assessment_date).to_f, assessed_row[:average_turnaround_days]
  end

  def test_resubmitted_task_counts_as_waiting_not_assessed
    task = task_for(0, status: TaskStatus.ready_for_feedback, submitted: @now - 1.day, assessed: @now - 4.days)

    row = row_for(@unit.feedback_turnaround_by_tutorial(now: @now), task)

    assert_equal 1, row[:waiting_count]
    assert_equal 0, row[:assessed_count]
    assert_nil row[:average_turnaround_days]
  end

  def test_task_assessed_without_a_submission_is_not_counted
    # Task#assess sets the submission date to the assessment date when nothing was submitted
    task = task_for(0, status: TaskStatus.complete, submitted: @now - 2.days, assessed: @now - 2.days)

    row = row_for(@unit.feedback_turnaround_by_tutorial(now: @now), task)

    assert_equal 0, row[:assessed_count]
  end

  def test_assessed_since_only_counts_recent_feedback
    old = task_for(0, status: TaskStatus.complete, submitted: @now - 20.days, assessed: @now - 15.days)
    task_for(1, status: TaskStatus.complete, submitted: @now - 3.days, assessed: @now - 1.day)

    all_rows = @unit.feedback_turnaround_by_tutorial(now: @now)
    recent_rows = @unit.feedback_turnaround_by_tutorial(now: @now, assessed_since: @now - 7.days)

    assert_equal 2, all_rows.sum { |row| row[:assessed_count] }
    assert_equal 1, recent_rows.sum { |row| row[:assessed_count] }
    assert_not_nil row_for(all_rows, old)
  end

  def test_tutor_can_get_feedback_turnaround
    task_for(0, status: TaskStatus.ready_for_feedback, submitted: @now - 3.days)
    tutor = @projects[0].tutor_for(@td) || @unit.main_convenor_user

    add_auth_header_for(user: tutor)
    get "/api/units/#{@unit.id}/feedback_turnaround"

    assert_equal 200, last_response.status, last_response_body
    assert_equal 1, last_response_body.sum { |row| row['waiting_count'] }
    assert(last_response_body.all? { |row| row.key?('average_turnaround_days') && row.key?('tutor_name') })
  end

  def test_student_cannot_get_feedback_turnaround
    add_auth_header_for(user: @projects[0].student)
    get "/api/units/#{@unit.id}/feedback_turnaround"

    assert_equal 403, last_response.status
  end
end
