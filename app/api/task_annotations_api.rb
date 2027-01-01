require 'grape'

# Tutors annotate a student's submission PDF (pins, highlights and drawings with
# comments). Students and other readers of the task see them read-only.
class TaskAnnotationsApi < Grape::API
  helpers AuthenticationHelpers
  helpers AuthorisationHelpers

  before do
    authenticated?
  end

  helpers do
    def annotation_task
      project = Project.find(params[:project_id])
      task_definition = project.unit.task_definitions.find(params[:task_definition_id])
      [project, project.task_for_task_definition(task_definition)]
    end

    def authorise_annotation_change!(project, task)
      unless authorise? current_user, project, :assess
        error!({ error: 'Only staff can annotate submissions' }, 403)
      end

      claim = task.active_overflow_task_claim
      return if claim.blank?

      unit_role = project.unit.unit_role_for(current_user)
      if unit_role && unit_role.id != claim.claimed_by_unit_role_id
        error!({ error: 'This task is currently being reviewed by another tutor. Please try again later.' }, 403)
      end
    end

    def verify_submission_version!(task, required: false)
      provided = declared(params, include_missing: false)
      unless provided.key?(:submission_version)
        error!({ error: 'The submission version being annotated was not sent' }, 400) if required
        return
      end

      return if provided[:submission_version].presence == task.submission_version

      error!(
        {
          error: 'A newer submission PDF has been uploaded since you opened this task. ' \
                 'Reload to view the latest submission.'
        },
        409
      )
    end
  end

  desc 'Get the annotations on the current submission PDF of a task'
  params do
    requires :project_id, type: Integer
    requires :task_definition_id, type: Integer
  end
  get '/projects/:project_id/task_def_id/:task_definition_id/annotations' do
    project, task = annotation_task

    unless authorise? current_user, project, :get_submission
      error!({ error: 'You cannot read the annotations for this task' }, 403)
    end

    {
      submission_version: task.submission_version,
      annotations: Entities::TaskAnnotationEntity.represent(
        task.current_annotations,
        user: current_user
      )
    }
  end

  desc 'Add annotations to the current submission PDF of a task'
  params do
    requires :project_id, type: Integer
    requires :task_definition_id, type: Integer
    optional :submission_version, type: String, desc: 'The submission_version of the PDF the viewer had open'
    requires :annotations, type: Array, desc: 'The annotations to add' do
      requires :kind, type: String, values: TaskAnnotation::KINDS
      requires :page, type: Integer
      requires :x, type: Float
      requires :y, type: Float
      optional :width, type: Float, default: 0
      optional :height, type: Float, default: 0
      optional :comment, type: String
      optional :editor_data, type: Hash, desc: 'The serialized pdf.js editor, for highlights and drawings'
    end
  end
  post '/projects/:project_id/task_def_id/:task_definition_id/annotations' do
    project, task = annotation_task
    authorise_annotation_change!(project, task)

    error!({ error: 'This task has no submission PDF to annotate' }, 400) unless task.has_pdf
    error!({ error: 'No annotations were sent' }, 400) if params[:annotations].empty?
    error!({ error: 'Too many annotations in one save' }, 400) if params[:annotations].length > 200
    verify_submission_version!(task, required: true)

    created = begin
      TaskAnnotation.transaction do
        task.reload
        verify_submission_version!(task, required: true)
        uploaded_at = task.submission_uploaded_at

        params[:annotations].map do |attrs|
          task.annotations.create!(
            user: current_user,
            submission_uploaded_at: uploaded_at,
            kind: attrs[:kind],
            page: attrs[:page],
            x: attrs[:x],
            y: attrs[:y],
            width: attrs[:width],
            height: attrs[:height],
            comment: attrs[:comment].presence,
            editor_data: attrs[:editor_data]
          )
        end
      end
    rescue ActiveRecord::RecordInvalid => e
      error!({ error: e.record.errors.full_messages.to_sentence }, 400)
    end

    task.add_annotation_comment(current_user, created.length)

    logger.info("#{current_user.username} - added #{created.length} annotations to task #{task.id}")

    present created, with: Entities::TaskAnnotationEntity, user: current_user
  end

  desc 'Change the comment or position of an annotation'
  params do
    requires :project_id, type: Integer
    requires :task_definition_id, type: Integer
    requires :id, type: Integer
    optional :submission_version, type: String, desc: 'The submission_version of the PDF the viewer had open'
    optional :comment, type: String
    optional :x, type: Float
    optional :y, type: Float
    optional :width, type: Float
    optional :height, type: Float
    optional :editor_data, type: Hash
  end
  put '/projects/:project_id/task_def_id/:task_definition_id/annotations/:id' do
    project, task = annotation_task
    authorise_annotation_change!(project, task)
    verify_submission_version!(task, required: false)

    annotation = task.current_annotations.find(params[:id])
    error!({ error: 'You can only change your own annotations' }, 403) unless annotation.editable_by?(current_user)

    changes = declared(params, include_missing: false).slice(:comment, :x, :y, :width, :height, :editor_data)
    changes[:comment] = changes[:comment].presence if changes.key?(:comment)

    error!({ error: annotation.errors.full_messages.to_sentence }, 400) unless annotation.update(changes)

    present annotation, with: Entities::TaskAnnotationEntity, user: current_user
  end

  desc 'Delete an annotation'
  params do
    requires :project_id, type: Integer
    requires :task_definition_id, type: Integer
    requires :id, type: Integer
  end
  delete '/projects/:project_id/task_def_id/:task_definition_id/annotations/:id' do
    project, task = annotation_task
    authorise_annotation_change!(project, task)

    annotation = task.current_annotations.find(params[:id])
    error!({ error: 'You can only delete your own annotations' }, 403) unless annotation.editable_by?(current_user)

    annotation.destroy
    present annotation.destroyed?, with: Grape::Presenters::Presenter
  end
end
