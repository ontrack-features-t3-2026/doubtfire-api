require 'test_helper'

class SubmissionAnnotationTest < ActiveSupport::TestCase
  def setup
    super
    @unit = FactoryBot.create(:unit, student_count: 1, task_count: 1)
    @project = @unit.active_projects.first
    @task = @project.task_for_task_definition(@unit.task_definitions.first)
    @task.update!(file_uploaded_at: 2.days.ago.change(usec: 0))
    @convenor = @unit.main_convenor_user
  end

  def teardown
    @unit.destroy
    super
  end

  def build_pin(**attributes)
    SubmissionAnnotation.new({ task: @task, user: @convenor, pdf_uploaded_at: @task.file_uploaded_at, page: 1, x: 0.5, y: 0.5 }.merge(attributes))
  end

  def test_a_pin_needs_a_page_and_a_position_on_the_page
    assert build_pin.valid?
    assert_not build_pin(page: 0).valid?
    assert_not build_pin(x: -0.1).valid?
    assert_not build_pin(x: 1.1).valid?
    assert_not build_pin(y: 1.5).valid?
    assert_not build_pin(pdf_uploaded_at: nil).valid?
  end

  def test_the_linked_comment_must_be_on_the_same_task
    other_task = @unit.active_projects.where.not(id: @project.id).first&.task_for_task_definition(@unit.task_definitions.first)
    other_task ||= FactoryBot.create(:task, task_definition: @unit.task_definitions.first)
    other_comment = other_task.add_text_comment(@convenor, 'A comment on someone else')

    assert_not build_pin(task_comment: other_comment).valid?
  end

  def test_a_resubmission_starts_a_clean_page_and_old_pins_stay_with_the_old_pdf
    old_pin = build_pin
    old_pin.save!
    assert_includes SubmissionAnnotation.for_current_pdf(@task), old_pin
    assert old_pin.on_current_pdf?

    # The student resubmits: the task gets a new file_uploaded_at
    @task.update!(file_uploaded_at: Time.zone.now.change(usec: 0))

    assert_empty SubmissionAnnotation.for_current_pdf(@task)
    assert_not old_pin.reload.on_current_pdf?
    assert_includes @task.submission_annotations.for_pdf_version(old_pin.pdf_uploaded_at), old_pin
  end

  def test_deleting_the_comment_deletes_its_pin
    comment = @task.add_text_comment(@convenor, 'Check this paragraph')
    pin = build_pin(task_comment: comment)
    pin.save!

    comment.destroy

    assert_not SubmissionAnnotation.exists?(pin.id)
  end

  def test_no_pins_are_current_when_nothing_has_been_submitted
    build_pin.save!
    @task.update!(file_uploaded_at: nil)

    assert_empty SubmissionAnnotation.for_current_pdf(@task)
  end
end
