require 'test_helper'

class TaskAnnotationTest < ActiveSupport::TestCase
  def setup_task
    project = FactoryBot.create(:project)
    unit = project.unit
    task = project.task_for_task_definition(unit.task_definitions.first)
    task.update!(task_status: TaskStatus.ready_for_feedback)
    task.add_status_comment(project.student, TaskStatus.ready_for_feedback)
    [task, unit.main_convenor_user]
  end

  def annotate(task, user)
    task.annotations.create!(user: user, submission_uploaded_at: task.file_uploaded_at, kind: 'pin', page: 1, x: 0.5, y: 0.5)
  end

  def test_annotations_count_as_feedback_for_complete
    task, tutor = setup_task

    assert_nil task.trigger_transition(trigger: 'complete', by_user: tutor, check_feedback: true)

    task.reload
    annotate(task, tutor)

    assert task.trigger_transition(trigger: 'complete', by_user: tutor, check_feedback: true)
    assert_equal TaskStatus.complete, task.task_status
  end

  def test_student_annotation_is_not_feedback
    task, tutor = setup_task
    annotate(task, task.project.student)

    assert_nil task.trigger_transition(trigger: 'complete', by_user: tutor, check_feedback: true)
  end

  def test_recent_annotations_count_as_feedback_for_fix_and_redo
    travel_to Time.zone.parse('2026-05-13 10:00:00 UTC') do
      task, tutor = setup_task
      annotate(task, tutor).update!(created_at: 11.minutes.ago)

      assert_nil task.trigger_transition(trigger: 'fix', by_user: tutor, check_feedback: true)

      task.reload
      annotate(task, tutor)

      assert task.trigger_transition(trigger: 'fix', by_user: tutor, check_feedback: true)
      assert_equal TaskStatus.fix_and_resubmit, task.task_status
    end
  end

  def test_validates_position_and_kind
    task, tutor = setup_task
    annotation = task.annotations.new(user: tutor, kind: 'stamp', page: 0, x: -0.1, y: 2, comment: 'a' * 2001)

    assert_not annotation.valid?
    %i[kind page x y comment].each { |field| assert annotation.errors[field].any?, "expected an error on #{field}" }
  end

  def test_editor_data_round_trips_as_json
    task, tutor = setup_task
    annotation = task.annotations.create!(user: tutor, kind: 'highlight', page: 1, x: 0.1, y: 0.1, width: 0.2, height: 0.05,
                                          editor_data: { 'color' => [1, 2, 3], 'quadPoints' => [0.1, 0.2] })

    assert_equal [1, 2, 3], TaskAnnotation.find(annotation.id).editor_data['color']
  end

  def test_destroying_a_task_removes_its_annotations
    task, tutor = setup_task
    annotation = annotate(task, tutor)

    task.destroy

    assert_not TaskAnnotation.exists?(annotation.id)
  end
end
