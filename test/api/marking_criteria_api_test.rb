require 'test_helper'

class MarkingCriteriaApiTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def setup
    @unit = FactoryBot.create(:unit, student_count: 1, task_count: 1)
    @task_definition = @unit.task_definitions.first
    @project = @unit.active_projects.first
    @student = @project.student
    @tutor = FactoryBot.create(:user, :tutor)
    @unit.employ_staff(@tutor, Role.tutor)
    @convenor = @unit.main_convenor_user
  end

  def criteria_url(task_definition = @task_definition)
    "/api/units/#{@unit.id}/task_definitions/#{task_definition.id}/marking_criteria"
  end

  def task_url(project = @project, task_definition = @task_definition)
    "/api/projects/#{project.id}/task_def_id/#{task_definition.id}"
  end

  def results_url(project = @project, task_definition = @task_definition)
    "#{task_url(project, task_definition)}/marking_criteria_results"
  end

  # Tutors must leave feedback before completing a task (existing OnTrack rule)
  def give_feedback(task, tutor = @tutor)
    task.add_text_comment(tutor, 'Feedback before sign-off')
  end

  def enable_with_criteria(count = 2, task_definition = @task_definition)
    task_definition.update!(marking_criteria_enabled: true)
    count.times.map { |i| task_definition.marking_criteria.create!(title: "Criterion #{i + 1}", position: i) }
  end

  # --- Switching it on, and writing criteria -----------------------------------------

  def test_convenor_can_switch_on_marking_criteria
    add_auth_header_for(user: @convenor)
    put_json "/api/units/#{@unit.id}/task_definitions/#{@task_definition.id}",
             { task_def: { marking_criteria_enabled: true } }

    assert_equal 200, last_response.status, last_response_body
    assert @task_definition.reload.marking_criteria_enabled
    assert_equal true, last_response_body['marking_criteria_enabled']
  end

  def test_convenor_can_add_update_and_delete_criteria
    add_auth_header_for(user: @convenor)

    post_json criteria_url, { title: 'Code quality', description: 'Readable, well named, no dead code' }
    assert_equal 201, last_response.status, last_response_body
    criterion_id = last_response_body['id']
    assert_equal 'Code quality', last_response_body['title']
    assert_equal 0, last_response_body['position']

    post_json criteria_url, { title: 'Testing' }
    assert_equal 1, last_response_body['position'], 'new criteria go to the end'

    put_json "#{criteria_url}/#{criterion_id}", { title: 'Code style' }
    assert_equal 200, last_response.status, last_response_body
    assert_equal 'Code style', MarkingCriterion.find(criterion_id).title

    delete "#{criteria_url}/#{criterion_id}"
    assert_equal 204, last_response.status
    assert_not MarkingCriterion.exists?(criterion_id)
  end

  def test_admin_can_add_criteria
    add_auth_header_for(user: FactoryBot.create(:user, :admin))
    post_json criteria_url, { title: 'Design' }
    assert_equal 201, last_response.status, last_response_body
  end

  def test_tutors_and_students_cannot_write_criteria
    criterion = enable_with_criteria(1).first

    [@tutor, @student].each do |user|
      add_auth_header_for(user: user)

      post_json criteria_url, { title: 'Sneaky' }
      assert_equal 403, last_response.status, "#{user.username} should not add criteria"

      put_json "#{criteria_url}/#{criterion.id}", { title: 'Changed' }
      assert_equal 403, last_response.status, "#{user.username} should not edit criteria"

      delete "#{criteria_url}/#{criterion.id}"
      assert_equal 403, last_response.status, "#{user.username} should not delete criteria"
    end

    assert_equal 1, @task_definition.marking_criteria.count
    assert_equal 'Criterion 1', criterion.reload.title
  end

  def test_everyone_in_the_unit_can_read_criteria_in_order
    @task_definition.marking_criteria.create!(title: 'Second', position: 1)
    @task_definition.marking_criteria.create!(title: 'First', position: 0)

    [@student, @tutor, @convenor].each do |user|
      add_auth_header_for(user: user)
      get criteria_url
      assert_equal 200, last_response.status, last_response_body
      assert_equal %w[First Second], last_response_body.map { |c| c['title'] }
    end
  end

  def test_outsiders_cannot_read_criteria
    add_auth_header_for(user: FactoryBot.create(:user, :student))
    get criteria_url
    assert_equal 403, last_response.status
  end

  def test_a_task_has_at_most_six_criteria
    enable_with_criteria(MarkingCriterion::MAX_PER_TASK)

    add_auth_header_for(user: @convenor)
    post_json criteria_url, { title: 'One too many' }

    assert_equal 400, last_response.status
    assert_match(/at most 6/, last_response_body['error'])
  end

  def test_criteria_need_a_title
    add_auth_header_for(user: @convenor)
    post_json criteria_url, { title: '' }
    assert_equal 400, last_response.status
  end

  # --- Rating, and the sign-off gate -----------------------------------------------

  def test_tutor_cannot_complete_until_every_criterion_is_rated
    first, second = enable_with_criteria(2)
    task = @project.task_for_task_definition(@task_definition)
    give_feedback(task)

    add_auth_header_for(user: @tutor)

    put_json task_url, { trigger: 'complete' }
    assert_equal 403, last_response.status
    assert_match(/Rate every marking criterion.*2 not rated/, last_response_body['error'])
    assert_not_equal TaskStatus.complete, task.reload.task_status

    # Save part way, as the tutor reads the submission
    put_json results_url, { results: [{ marking_criterion_id: first.id, level: 'good' }] }
    assert_equal 200, last_response.status, last_response_body

    put_json task_url, { trigger: 'complete' }
    assert_equal 403, last_response.status
    assert_match(/1 not rated/, last_response_body['error'])

    put_json results_url, { results: [{ marking_criterion_id: second.id, level: 'excellent' }] }
    assert_equal 200, last_response.status, last_response_body

    put_json task_url, { trigger: 'complete' }
    assert_equal 200, last_response.status, last_response_body
    assert_equal TaskStatus.complete, task.reload.task_status

    result = task.marking_criterion_results.find_by(marking_criterion: second)
    assert_equal 'excellent', result.level
    assert_equal @tutor.id, result.assessor_id
  end

  def test_rubric_is_only_required_for_complete
    enable_with_criteria(1)
    task = @project.task_for_task_definition(@task_definition)

    add_auth_header_for(user: @tutor)
    put_json task_url, { trigger: 'discuss' }

    assert_equal 200, last_response.status, last_response_body
    assert_equal TaskStatus.discuss, task.reload.task_status
  end

  def test_csv_upload_cannot_skip_the_rubric
    enable_with_criteria(1)
    task = @project.task_for_task_definition(@task_definition)

    task.trigger_transition(trigger: 'complete', by_user: @tutor)

    assert_not_equal TaskStatus.complete, task.reload.task_status
    assert_match(/Rate every marking criterion/, task.errors.full_messages.to_sentence)
  end

  def test_tasks_without_the_switch_complete_as_before
    @task_definition.marking_criteria.create!(title: 'Ignored while switched off')
    task = @project.task_for_task_definition(@task_definition)
    give_feedback(task)

    add_auth_header_for(user: @tutor)
    put_json task_url, { trigger: 'complete' }

    assert_equal 200, last_response.status, last_response_body
    assert_equal TaskStatus.complete, task.reload.task_status
  end

  def test_switch_on_with_no_criteria_does_not_block
    @task_definition.update!(marking_criteria_enabled: true)
    task = @project.task_for_task_definition(@task_definition)
    give_feedback(task)

    add_auth_header_for(user: @tutor)
    put_json task_url, { trigger: 'complete' }

    assert_equal 200, last_response.status, last_response_body
    assert_equal TaskStatus.complete, task.reload.task_status
  end

  def test_rerating_updates_the_single_result
    criterion = enable_with_criteria(1).first

    add_auth_header_for(user: @tutor)
    put_json results_url, { results: [{ marking_criterion_id: criterion.id, level: 'satisfactory' }] }
    put_json results_url, { results: [{ marking_criterion_id: criterion.id, level: 'good' }] }

    task = @project.task_for_task_definition(@task_definition)
    assert_equal 1, task.marking_criterion_results.count
    assert_equal 'good', task.marking_criterion_results.first.level
  end

  def test_invalid_ratings_are_rejected
    enable_with_criteria(1)
    other_td = FactoryBot.create(:task_definition, unit: @unit)
    other_criterion = other_td.marking_criteria.create!(title: 'Other task')
    criterion = @task_definition.marking_criteria.first

    add_auth_header_for(user: @tutor)

    put_json results_url, { results: [{ marking_criterion_id: criterion.id, level: 'amazing' }] }
    assert_equal 400, last_response.status

    put_json results_url, { results: [{ marking_criterion_id: other_criterion.id, level: 'good' }] }
    assert_equal 404, last_response.status
  end

  def test_rating_needs_the_switch_on
    criterion = @task_definition.marking_criteria.create!(title: 'Off')

    add_auth_header_for(user: @tutor)
    put_json results_url, { results: [{ marking_criterion_id: criterion.id, level: 'good' }] }

    assert_equal 400, last_response.status
  end

  def test_students_cannot_rate_their_own_task
    criterion = enable_with_criteria(1).first

    add_auth_header_for(user: @student)
    put_json results_url, { results: [{ marking_criterion_id: criterion.id, level: 'excellent' }] }

    assert_equal 403, last_response.status
    assert_equal 0, MarkingCriterionResult.count
  end

  def test_students_see_their_ratings_only_once_complete
    criterion = enable_with_criteria(1).first

    add_auth_header_for(user: @tutor)
    put_json results_url, { results: [{ marking_criterion_id: criterion.id, level: 'good' }] }

    get results_url
    assert_equal 1, last_response_body.count, 'staff see ratings while marking'

    add_auth_header_for(user: @student)
    get results_url
    assert_equal 200, last_response.status
    assert_empty last_response_body, 'students wait for sign-off'

    give_feedback(@project.task_for_task_definition(@task_definition))
    add_auth_header_for(user: @tutor)
    put_json task_url, { trigger: 'complete' }
    assert_equal 200, last_response.status, last_response_body

    add_auth_header_for(user: @student)
    get results_url
    assert_equal [{ 'marking_criterion_id' => criterion.id, 'level' => 'good' }],
                 last_response_body.map { |r| r.slice('marking_criterion_id', 'level') }
  end

  def test_other_students_cannot_see_ratings
    add_auth_header_for(user: FactoryBot.create(:user, :student))
    get results_url
    assert_equal 403, last_response.status
  end

  # --- Staff overview of every rating a student has had -----------------------------------

  def test_staff_see_every_rating_across_the_unit
    second_task = FactoryBot.create(:task_definition, unit: @unit)
    first = enable_with_criteria(2)
    second = enable_with_criteria(1, second_task)

    add_auth_header_for(user: @tutor)
    put_json results_url, { results: [{ marking_criterion_id: first[0].id, level: 'good' },
                                      { marking_criterion_id: first[1].id, level: 'excellent' }] }
    put_json results_url(@project, second_task), { results: [{ marking_criterion_id: second[0].id, level: 'good' }] }

    [@tutor, @convenor].each do |staff|
      add_auth_header_for(user: staff)
      get "/api/projects/#{@project.id}/marking_criteria_results"

      assert_equal 200, last_response.status, last_response_body
      assert_equal %w[excellent good good], last_response_body.map { |r| r['level'] }.sort
      rating = last_response_body.find { |r| r['marking_criterion_id'] == second[0].id }
      assert_equal second_task.id, rating['task_definition_id']
      assert_equal second_task.abbreviation, rating['task_abbreviation']
      assert_equal 'Criterion 1', rating['criterion_title']
    end
  end

  def test_students_cannot_use_the_staff_overview
    criterion = enable_with_criteria(1).first
    add_auth_header_for(user: @tutor)
    put_json results_url, { results: [{ marking_criterion_id: criterion.id, level: 'good' }] }

    [@student, FactoryBot.create(:user, :student)].each do |user|
      add_auth_header_for(user: user)
      get "/api/projects/#{@project.id}/marking_criteria_results"
      assert_equal 403, last_response.status
    end
  end

  def test_deleting_a_criterion_removes_its_ratings
    criterion = enable_with_criteria(1).first
    task = @project.task_for_task_definition(@task_definition)
    task.save_marking_criterion_results([{ marking_criterion_id: criterion.id, level: 'good' }], @tutor)

    add_auth_header_for(user: @convenor)
    delete "#{criteria_url}/#{criterion.id}"

    assert_equal 204, last_response.status
    assert_equal 0, task.marking_criterion_results.count
  end

  # --- Group tasks --------------------------------------------------------------------

  def test_group_task_ratings_are_copied_to_every_member
    unit = FactoryBot.create(:unit, student_count: 2, task_count: 1, group_sets: 1, group_tasks: [{ idx: 0, gs: 0 }])
    td = unit.task_definitions.first
    td.update!(marking_criteria_enabled: true)
    criterion = td.marking_criteria.create!(title: 'Teamwork')
    first_project, second_project = unit.active_projects.first(2)
    group = FactoryBot.create(:group, group_set: unit.group_sets.first)
    group.add_member(first_project)
    group.add_member(second_project)
    tutor = FactoryBot.create(:user, :tutor)
    unit.employ_staff(tutor, Role.tutor)
    give_feedback(first_project.task_for_task_definition(td), tutor)

    add_auth_header_for(user: tutor)
    put_json "/api/projects/#{first_project.id}/task_def_id/#{td.id}/marking_criteria_results",
             { results: [{ marking_criterion_id: criterion.id, level: 'excellent' }] }
    assert_equal 200, last_response.status, last_response_body

    second_task = second_project.task_for_task_definition(td)
    assert_equal 'excellent', second_task.marking_criterion_results.first&.level

    put_json "/api/projects/#{first_project.id}/task_def_id/#{td.id}", { trigger: 'complete' }
    assert_equal 200, last_response.status, last_response_body
    assert_equal TaskStatus.complete, second_task.reload.task_status
  end

  # --- Rollover, and the removed bulk sign-off -----------------------------------------

  def test_rollover_copies_criteria
    unit = FactoryBot.create(:unit, teaching_period: TeachingPeriod.find(3), with_students: false, task_count: 1)
    td = unit.task_definitions.first
    td.update!(marking_criteria_enabled: true)
    td.marking_criteria.create!(title: 'Design', description: 'Clear structure', position: 0)

    unit2 = unit.rollover TeachingPeriod.find(2), nil, nil, nil
    new_td = unit2.task_definitions.find_by(abbreviation: td.abbreviation)

    assert new_td.marking_criteria_enabled
    assert_equal [['Design', 'Clear structure']], new_td.marking_criteria.map { |c| [c.title, c.description] }
  ensure
    unit2&.destroy
    unit&.destroy
  end

  def test_bulk_week_end_sign_off_is_gone
    task = @project.task_for_task_definition(@task_definition)
    task.trigger_transition(trigger: 'discuss', by_user: @tutor)

    add_auth_header_for(user: @tutor)
    put_json "/api/projects/#{@project.id}", { trigger: 'trigger_week_end' }

    assert_equal 403, last_response.status
    assert_equal TaskStatus.discuss, task.reload.task_status
  end
end
