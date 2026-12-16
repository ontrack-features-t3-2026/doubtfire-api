require 'test_helper'

class CrossUnitDashboardApiTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def test_returns_current_students_projects
    user = FactoryBot.create(:user, :student, enrol_in: 2)
    other_user = FactoryBot.create(:user, :student, enrol_in: 1)

    add_auth_header_for(user: user)

    get '/api/dashboard/projects'

    assert_equal 200, last_response.status

    data = last_response_body
    assert_equal 2, data.count
    assert_equal user.projects.pluck(:id).sort,
                 data.map { |project| project['id'] }.sort

    data.each do |project|
      assert_equal user.id, project['user_id']
      assert_not_includes other_user.projects.pluck(:id), project['id']
    end
  end

  def test_includes_tasks_and_task_definitions
    user = FactoryBot.create(:user, :student, enrol_in: 1)
    project = user.projects.first

    definition = FactoryBot.create(:task_definition, unit: project.unit)
    FactoryBot.create(:task, project: project, task_definition: definition)

    assert project.tasks.exists?
    assert project.unit.task_definitions.exists?

    add_auth_header_for(user: user)

    get '/api/dashboard/projects'

    assert_equal 200, last_response.status

    data = last_response_body.first

    assert_equal project.id, data['id']
    assert_equal project.unit.id, data['unit']['id']
    assert_kind_of Array, data['tasks']
    assert_kind_of Array, data['unit']['task_definitions']

    data['unit']['task_definitions'].each do |td|
      refute td.key?('plagiarism_warn_pct')
      refute td.key?('overseer_image_id')
      refute td.key?('overseer_resource_files')
      refute td.key?('has_task_assessment_script')
      refute td.key?('has_task_assessment_resources')
    end

    assert_equal project.unit.task_definitions.pluck(:id).sort,
                 data['unit']['task_definitions'].map { |td| td['id'] }.sort

    assert_equal project.tasks.pluck(:id).sort,
                 data['tasks'].map { |task| task['id'] }.sort
  end

  def test_supports_inactive_units
    user = FactoryBot.create(:user, :student, enrol_in: 2)
    user.projects.last.unit.update!(active: false)

    add_auth_header_for(user: user)

    get '/api/dashboard/projects'
    assert_equal 200, last_response.status
    assert_equal 1, last_response_body.count

    get '/api/dashboard/projects?include_inactive=true'
    assert_equal 200, last_response.status
    assert_equal 2, last_response_body.count
  end

  def test_excludes_unenrolled_projects
    user = FactoryBot.create(:user, :student, enrol_in: 2)
    excluded_project = user.projects.last
    excluded_project.update!(enrolled: false)

    add_auth_header_for(user: user)

    get '/api/dashboard/projects?include_inactive=true'

    assert_equal 200, last_response.status
    assert_equal 1, last_response_body.count
    assert_not_includes last_response_body.map { |p| p['id'] },
                        excluded_project.id
  end

  def test_does_not_update_last_viewed_at
    user = FactoryBot.create(:user, :student, enrol_in: 1)
    project = user.projects.first
    original_timestamp = project.last_viewed_at

    add_auth_header_for(user: user)

    get '/api/dashboard/projects'

    assert_equal 200, last_response.status
    assert_equal original_timestamp, project.reload.last_viewed_at
  end

  def test_returns_empty_array_without_projects
    user = FactoryBot.create(:user, :student)

    add_auth_header_for(user: user)

    get '/api/dashboard/projects'

    assert_equal 200, last_response.status
    assert_empty last_response_body
  end

  def test_requires_authentication
    get '/api/dashboard/projects'

    assert_includes [401, 403], last_response.status
  end
end
