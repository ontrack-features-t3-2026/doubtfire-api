require 'grape'

# Marking criteria (a rubric) for a task.
#
# - Convenors and admins write the criteria for a task definition.
# - Everyone in the unit can read them, so students see the rubric before they submit.
# - Tutors (and other staff who can assess) rate a student's task against each criterion.
#   A task with the rubric switched on cannot be marked complete until every criterion is rated.
# - Students see their own ratings once the task is complete.
class MarkingCriteriaApi < Grape::API
  helpers AuthenticationHelpers
  helpers AuthorisationHelpers

  before do
    authenticated?
  end

  helpers do
    def criteria_task_definition
      unit = Unit.find(params[:unit_id])
      [unit, unit.task_definitions.find(params[:task_def_id])]
    end

    def authorise_manage_criteria!(task_definition)
      return if authorise? current_user, task_definition, :manage_marking_criteria

      error!({ error: 'Not authorised to manage marking criteria for this task' }, 403)
    end
  end

  desc 'Get the marking criteria for a task definition'
  params do
    requires :unit_id, type: Integer, desc: 'The unit the task definition belongs to'
    requires :task_def_id, type: Integer, desc: 'The task definition'
  end
  get '/units/:unit_id/task_definitions/:task_def_id/marking_criteria' do
    unit, task_definition = criteria_task_definition

    unless authorise? current_user, unit, :get_unit
      error!({ error: 'Not authorised to view this unit' }, 403)
    end

    present task_definition.marking_criteria, with: Entities::MarkingCriterionEntity
  end

  desc 'Add a marking criterion to a task definition'
  params do
    requires :unit_id, type: Integer, desc: 'The unit the task definition belongs to'
    requires :task_def_id, type: Integer, desc: 'The task definition'
    requires :title, type: String, desc: 'Short name of the criterion'
    optional :description, type: String, desc: 'What a tutor looks for when rating this criterion'
    optional :position, type: Integer, desc: 'Display order, lowest first'
  end
  post '/units/:unit_id/task_definitions/:task_def_id/marking_criteria' do
    _unit, task_definition = criteria_task_definition
    authorise_manage_criteria!(task_definition)

    position = params[:position] || (task_definition.marking_criteria.maximum(:position) || -1) + 1
    criterion = task_definition.marking_criteria.build(
      title: params[:title],
      description: params[:description],
      position: position
    )

    error!({ error: criterion.errors.full_messages.to_sentence }, 400) unless criterion.save

    present criterion, with: Entities::MarkingCriterionEntity
  end

  desc 'Update a marking criterion'
  params do
    requires :unit_id, type: Integer, desc: 'The unit the task definition belongs to'
    requires :task_def_id, type: Integer, desc: 'The task definition'
    requires :id, type: Integer, desc: 'The marking criterion'
    optional :title, type: String, desc: 'Short name of the criterion'
    optional :description, type: String, desc: 'What a tutor looks for when rating this criterion'
    optional :position, type: Integer, desc: 'Display order, lowest first'
  end
  put '/units/:unit_id/task_definitions/:task_def_id/marking_criteria/:id' do
    _unit, task_definition = criteria_task_definition
    authorise_manage_criteria!(task_definition)

    criterion = task_definition.marking_criteria.find(params[:id])
    updates = declared(params, include_missing: false).slice(:title, :description, :position)

    error!({ error: criterion.errors.full_messages.to_sentence }, 400) unless criterion.update(updates)

    present criterion, with: Entities::MarkingCriterionEntity
  end

  desc 'Delete a marking criterion, and the ratings given against it'
  params do
    requires :unit_id, type: Integer, desc: 'The unit the task definition belongs to'
    requires :task_def_id, type: Integer, desc: 'The task definition'
    requires :id, type: Integer, desc: 'The marking criterion'
  end
  delete '/units/:unit_id/task_definitions/:task_def_id/marking_criteria/:id' do
    _unit, task_definition = criteria_task_definition
    authorise_manage_criteria!(task_definition)

    task_definition.marking_criteria.find(params[:id]).destroy!
    status 204
    body false
  end

  desc "Get a student's marking criteria ratings for a task"
  params do
    requires :project_id, type: Integer, desc: 'The student project'
    requires :task_definition_id, type: Integer, desc: 'The task definition'
  end
  get '/projects/:project_id/task_def_id/:task_definition_id/marking_criteria_results' do
    project = Project.find(params[:project_id])
    task_definition = project.unit.task_definitions.find(params[:task_definition_id])

    unless authorise? current_user, project, :get
      error!({ error: 'Not authorised to view this task' }, 403)
    end

    task = project.tasks.find_by(task_definition: task_definition)

    # Students see their ratings once the task is signed off, not while the tutor is still marking.
    if task.nil? || (!authorise?(current_user, project, :assess) && task.task_status != TaskStatus.complete)
      present [], with: Entities::MarkingCriterionResultEntity
    else
      present task.marking_criterion_results, with: Entities::MarkingCriterionResultEntity
    end
  end

  desc "Get every marking criteria rating a student has had in the unit, for the staff overview"
  params do
    requires :project_id, type: Integer, desc: 'The student project'
  end
  get '/projects/:project_id/marking_criteria_results' do
    project = Project.find(params[:project_id])

    # Staff only: students see their ratings task by task, once each task is complete.
    unless authorise? current_user, project, :assess
      error!({ error: 'Not authorised to view this student\'s ratings' }, 403)
    end

    results = MarkingCriterionResult
              .joins(:task)
              .where(tasks: { project_id: project.id })
              .includes(marking_criterion: :task_definition)
              .order(:updated_at)

    present results, with: Entities::MarkingCriterionRatingEntity
  end

  desc "Save a tutor's marking criteria ratings for a task (all or some of the criteria)"
  params do
    requires :project_id, type: Integer, desc: 'The student project'
    requires :task_definition_id, type: Integer, desc: 'The task definition'
    requires :results, type: Array, desc: 'The ratings to save' do
      requires :marking_criterion_id, type: Integer, desc: 'The criterion being rated'
      requires :level, type: String, values: MarkingCriterionResult.levels.keys, desc: 'The level given'
    end
  end
  put '/projects/:project_id/task_def_id/:task_definition_id/marking_criteria_results' do
    project = Project.find(params[:project_id])
    task_definition = project.unit.task_definitions.find(params[:task_definition_id])

    unless authorise? current_user, project, :assess
      error!({ error: 'Not authorised to rate this task' }, 403)
    end

    unless task_definition.marking_criteria_enabled
      error!({ error: 'Marking criteria are not switched on for this task' }, 400)
    end

    task = project.task_for_task_definition(task_definition)

    begin
      results = task.save_marking_criterion_results(params[:results], current_user)
    rescue ActiveRecord::RecordNotFound => e
      error!({ error: e.message }, 404)
    rescue ActiveRecord::RecordInvalid => e
      error!({ error: e.record.errors.full_messages.to_sentence }, 400)
    end

    present results, with: Entities::MarkingCriterionResultEntity
  end
end
