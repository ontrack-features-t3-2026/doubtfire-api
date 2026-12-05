require 'grape'

# Pins that teaching staff place on a student's submitted PDF.
#
# A pin belongs to one submitted PDF version (see SubmissionAnnotation). Staff
# who can assess the project can create pins; anyone who can view the project
# (the student and their teaching staff) can read them. Only the author of a
# pin can move or delete it, and only while it is on the current PDF.
class SubmissionAnnotationsApi < Grape::API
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
  end

  desc 'List the pins on a submitted PDF',
       detail: 'By default returns the pins on the current PDF. Pass version=all for every version, or an ISO 8601 pdf_uploaded_at to read one earlier version.'
  params do
    optional :version, type: String, desc: "'current' (default), 'all', or an ISO 8601 pdf_uploaded_at timestamp"
  end
  get '/projects/:project_id/task_def_id/:task_definition_id/submission_annotations' do
    project, task = annotation_task

    unless authorise? current_user, project, :get
      error!({ error: 'You cannot read the annotations for this task' }, 403)
    end

    annotations = task.submission_annotations.includes(:user, :task_comment)

    annotations = case params[:version]
                  when nil, '', 'current'
                    annotations.merge(SubmissionAnnotation.for_current_pdf(task))
                  when 'all'
                    annotations
                  else
                    begin
                      annotations.for_pdf_version(Time.zone.iso8601(params[:version]))
                    rescue ArgumentError
                      error!({ error: 'version must be current, all, or an ISO 8601 timestamp' }, 400)
                    end
                  end

    present annotations.order(:page, :created_at), with: Entities::SubmissionAnnotationEntity
  end

  desc 'Place a pin on the current submitted PDF'
  params do
    requires :page, type: Integer, desc: 'The 1-based page number'
    requires :x, type: Float, desc: 'Horizontal position from the left edge, 0 to 1'
    requires :y, type: Float, desc: 'Vertical position from the top edge, 0 to 1'
    requires :comment, type: String, desc: 'The comment linked to this pin'
  end
  post '/projects/:project_id/task_def_id/:task_definition_id/submission_annotations' do
    project, task = annotation_task

    unless authorise? current_user, project, :assess
      error!({ error: 'Not authorised to annotate this submission' }, 403)
    end

    if task.file_uploaded_at.blank? || !task.has_pdf
      error!({ error: 'There is no submitted PDF to annotate' }, 403)
    end

    error!({ error: 'Comment text is empty' }, 403) if params[:comment].blank?

    annotation = nil
    SubmissionAnnotation.transaction do
      comment = task.add_text_comment(current_user, params[:comment])
      error!({ error: 'Comment duplicates the last comment, so it was not added' }, 403) if comment.nil?

      annotation = task.submission_annotations.create!(
        user: current_user,
        task_comment: comment,
        pdf_uploaded_at: task.file_uploaded_at,
        page: params[:page],
        x: params[:x],
        y: params[:y]
      )
    end

    logger.info("#{current_user.username} - added annotation #{annotation.id} to task #{task.id}")
    present annotation, with: Entities::SubmissionAnnotationEntity
  rescue ActiveRecord::RecordInvalid => e
    error!({ error: e.record.errors.full_messages.to_sentence }, 400)
  end

  desc 'Move a pin you placed on the current PDF'
  params do
    optional :page, type: Integer, desc: 'The 1-based page number'
    optional :x, type: Float, desc: 'Horizontal position from the left edge, 0 to 1'
    optional :y, type: Float, desc: 'Vertical position from the top edge, 0 to 1'
    at_least_one_of :page, :x, :y
  end
  put '/projects/:project_id/task_def_id/:task_definition_id/submission_annotations/:id' do
    project, task = annotation_task

    unless authorise? current_user, project, :assess
      error!({ error: 'Not authorised to annotate this submission' }, 403)
    end

    annotation = task.submission_annotations.find(params[:id])
    error!({ error: 'Only the author can move this pin' }, 403) unless annotation.user_id == current_user.id
    error!({ error: 'Pins on an earlier submission cannot be changed' }, 403) unless annotation.on_current_pdf?

    changes = %i[page x y].each_with_object({}) do |key, result|
      result[key] = params[key] unless params[key].nil?
    end
    annotation.update!(changes)
    present annotation, with: Entities::SubmissionAnnotationEntity
  rescue ActiveRecord::RecordInvalid => e
    error!({ error: e.record.errors.full_messages.to_sentence }, 400)
  end

  desc 'Delete a pin you placed on the current PDF, along with its comment'
  delete '/projects/:project_id/task_def_id/:task_definition_id/submission_annotations/:id' do
    project, task = annotation_task

    unless authorise? current_user, project, :assess
      error!({ error: 'Not authorised to annotate this submission' }, 403)
    end

    annotation = task.submission_annotations.find(params[:id])
    error!({ error: 'Only the author can delete this pin' }, 403) unless annotation.user_id == current_user.id
    error!({ error: 'Pins on an earlier submission cannot be changed' }, 403) unless annotation.on_current_pdf?

    comment = annotation.task_comment
    annotation.destroy!
    comment&.destroy
    true
  end
end
