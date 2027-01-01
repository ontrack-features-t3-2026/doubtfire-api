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

  def url(suffix = '', project: @project)
    "/api/projects/#{project.id}/task_def_id/#{@task_definition.id}/annotations#{suffix}"
  end

  def pin(page: 1, comment: 'Check this line')
    { kind: 'pin', page: page, x: 0.25, y: 0.5, comment: comment }
  end

  def test_tutor_can_add_annotations_and_student_is_told
    add_auth_header_for(user: @tutor)
    highlight = { kind: 'highlight', page: 2, x: 0.1, y: 0.2, width: 0.3, height: 0.02,
                  comment: 'Wrong formula', editor_data: { annotationType: 9, color: [255, 255, 0] } }

    post_json url, { submission_version: @task.submission_version, annotations: [pin, highlight] }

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
    assert_equal @task.submission_version, json['submission_version']
    assert_equal 1, json['annotations'].length
    assert_not json['annotations'].first['can_edit']

    post_json url, { submission_version: @task.submission_version, annotations: [pin] }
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

    assert_equal [current.id], JSON.parse(last_response.body)['annotations'].map { |a| a['id'] }
  end

  def test_rejects_annotations_when_a_newer_pdf_was_uploaded
    add_auth_header_for(user: @tutor)
    get url
    assert_equal 200, last_response.status
    viewed_version = JSON.parse(last_response.body)['submission_version']

    existing = @task.annotations.create!(
      user: @tutor,
      submission_uploaded_at: @task.file_uploaded_at,
      kind: 'pin',
      page: 1,
      x: 0.5,
      y: 0.5
    )

    # Missing submission_version is rejected.
    post_json url, { annotations: [pin] }
    assert_equal 400, last_response.status

    # Student uploads a new submission while the tutor is marking.
    @task.update!(file_uploaded_at: @task.file_uploaded_at + 5.seconds)

    post_json url, { submission_version: viewed_version, annotations: [pin] }
    assert_equal 409, last_response.status
    assert_equal 0, @task.reload.current_annotations.count
    assert_equal 0, @task.comments.where(type: 'TaskAnnotationComment').count

    put_json url("/#{existing.id}"), { submission_version: viewed_version, comment: 'Stale edit' }
    assert_equal 409, last_response.status
  end

  def test_group_members_share_annotations_across_member_tasks
    group_set = GroupSet.create!(name: 'Teams', unit: @unit, keep_groups_in_same_class: false)
    @task_definition.update!(group_set: group_set)

    teammate = FactoryBot.create(:user, :student)
    teammate_project = @unit.enrol_student(teammate, nil)
    group = Group.create!(group_set: group_set, name: 'Team 1', tutorial: @unit.tutorials.first)
    group.add_member(@project)
    group.add_member(teammate_project)
    group.save!

    @task.reload.create_submission_and_trigger_state_change(@student)
    teammate_task = teammate_project.task_for_task_definition(@task_definition)
    assert_equal @task.reload.file_uploaded_at, teammate_task.reload.file_uploaded_at

    # Even if pre-existing member tasks had skewed microsecond upload timestamps,
    # annotations are keyed to the shared group submission and visible to everyone.
    teammate_task.update!(file_uploaded_at: @task.file_uploaded_at + 1.second)
    give_task_a_pdf(@task)

    begin
      add_auth_header_for(user: @tutor)
      get url(project: teammate_project)
      assert_equal 200, last_response.status
      teammate_version = JSON.parse(last_response.body)['submission_version']
      assert_equal @task.submission_version, teammate_version

      post_json url(project: teammate_project), {
        submission_version: teammate_version,
        annotations: [pin(comment: 'Group note 1'), pin(page: 2, comment: 'Group note 2')]
      }
      assert_equal 201, last_response.status, last_response.body

      # Both group members see the chat message and both annotations.
      [@student, teammate].each_with_index do |member, idx|
        member_project = idx.zero? ? @project : teammate_project
        member_task = member_project.task_for_task_definition(@task_definition)
        assert member_task.all_comments.where(type: 'TaskAnnotationComment').exists?

        add_auth_header_for(user: member)
        get url(project: member_project)
        assert_equal 200, last_response.status
        body = JSON.parse(last_response.body)
        assert_equal ['Group note 1', 'Group note 2'], body['annotations'].map { |a| a['comment'] }
      end
    ensure
      FileUtils.rm_f(@task.final_pdf_path) if @task&.final_pdf_path
    end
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
    post_json url, { submission_version: @task.submission_version, annotations: [{ kind: 'pin', page: 1, x: 1.5, y: 0.5 }] }

    assert_equal 400, last_response.status
    assert_equal 0, @task.annotations.count
    assert_equal 0, @task.comments.where(type: 'TaskAnnotationComment').count
  end

  def test_rejects_unknown_kind_and_empty_list
    add_auth_header_for(user: @tutor)

    post_json url, { submission_version: @task.submission_version, annotations: [{ kind: 'stamp', page: 1, x: 0.5, y: 0.5 }] }
    assert_equal 400, last_response.status

    post_json url, { submission_version: @task.submission_version, annotations: [] }
    assert_equal 400, last_response.status
  end

  def test_cannot_annotate_without_a_pdf
    FileUtils.rm_f(@task.final_pdf_path)
    add_auth_header_for(user: @tutor)

    post_json url, { submission_version: @task.submission_version, annotations: [pin] }
    assert_equal 400, last_response.status
  end
end
