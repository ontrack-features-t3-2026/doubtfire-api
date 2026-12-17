# frozen_string_literal: true

require 'grape'

class SubmissionAnnotationsApi < Grape::API
  helpers AuthenticationHelpers
  helpers AuthorisationHelpers

  before do
    authenticated?
  end

  desc 'Get submission annotations for a task'
  params do
    optional :submission_version, type: String, desc: 'Submission version timestamp or identifier'
    optional :file_name, type: String, desc: 'Optional file name within a multi-file submission'
    optional :all_versions, type: Boolean, desc: 'Return annotations across all submission versions'
  end
  get '/projects/:project_id/task_def_id/:task_definition_id/annotations' do
    project = Project.find(params[:project_id])
    task_definition = project.unit.task_definitions.find(params[:task_definition_id])

    unless authorise?(current_user, project, :get_submission)
      error!({ error: 'Not authorised to view annotations for this task' }, 403)
    end

    return [] unless project.has_task_for_task_definition?(task_definition)

    task = project.task_for_task_definition(task_definition)
    scope = task.submission_annotations.includes(:user, :task_comment).order(page_number: :asc, created_at: :asc)

    unless params[:all_versions]
      version = params[:submission_version].presence || task.current_submission_version
      scope = scope.where(submission_version: version)
    end

    scope = scope.where(file_name: params[:file_name]) if params[:file_name].present?

    present scope.map(&:serialize), with: Grape::Presenters::Presenter
  end

  desc 'Create a tutor annotation and linked task comment on a submission'
  params do
    requires :annotation_type, type: String, values: SubmissionAnnotation::ANNOTATION_TYPES, desc: 'pin or highlight'
    requires :page_number, type: Integer, desc: '1-based PDF page number'
    requires :x, type: Float, desc: 'Normalized X coordinate (0.0 to 1.0)'
    requires :y, type: Float, desc: 'Normalized Y coordinate (0.0 to 1.0)'
    requires :comment, type: String, desc: 'Comment text linked to the annotation'
    optional :width, type: Float, desc: 'Normalized width (0.0 to 1.0)'
    optional :height, type: Float, desc: 'Normalized height (0.0 to 1.0)'
    optional :rects, type: Array, desc: 'Normalized highlight rectangles [{x, y, width, height}]'
    optional :selected_text, type: String, desc: 'Selected text for highlight annotations'
    optional :color, type: String, desc: 'Highlight or pin color'
    optional :submission_version, type: String, desc: 'Exact submission version identifier'
    optional :submission_history_id, type: Integer, desc: 'Optional submission_histories ID'
    optional :file_name, type: String, desc: 'Optional file name within a multi-file submission'
  end
  post '/projects/:project_id/task_def_id/:task_definition_id/annotations' do
    project = Project.find(params[:project_id])
    task_definition = project.unit.task_definitions.find(params[:task_definition_id])

    unless authorise?(current_user, project.unit, :provide_feedback)
      error!({ error: 'Not authorised to annotate this submission' }, 403)
    end

    comment_text = params[:comment].to_s.strip
    error!({ error: 'Annotation comment cannot be empty' }, 400) if comment_text.blank?

    task = project.task_for_task_definition(task_definition)

    if task.active_overflow_task_claim
      unit_role = project.unit.unit_role_for(current_user)
      if unit_role && unit_role.id != task.overflow_task_claim.claimed_by_unit_role_id
        error!({ error: 'This task is currently being reviewed by another tutor. Please try again later.' }, 403)
      end
    end

    submission_history = nil
    if params[:submission_history_id].present?
      submission_history = task.related_submission_histories.find_by(id: params[:submission_history_id])
      error!({ error: 'Submission history not found for this task' }, 404) if submission_history.nil?
    end

    version = params[:submission_version].presence ||
              submission_history&.submission_timestamp ||
              task.current_submission_version

    annotation = nil
    ActiveRecord::Base.transaction do
      annotation = SubmissionAnnotation.new(
        task: task,
        user: current_user,
        submission_history: submission_history,
        submission_version: version,
        file_name: params[:file_name].presence,
        annotation_type: params[:annotation_type],
        page_number: params[:page_number],
        x: params[:x],
        y: params[:y],
        width: params[:width],
        height: params[:height],
        selected_text: params[:selected_text].presence,
        color: params[:color].presence
      )
      if params[:rects].present?
        annotation.rects = params[:rects].map do |rect|
          {
            'x' => rect['x'].to_f,
            'y' => rect['y'].to_f,
            'width' => rect['width'].to_f,
            'height' => rect['height'].to_f
          }
        end
      end

      unless annotation.save
        error!({ error: annotation.errors.full_messages.to_sentence }, 400)
      end

      task.ensured_group_submission if task.group_task? && task.group

      recipient = current_user == project.student ? project.tutor_for(task_definition) : project.student
      task_comment = TaskComment.new(
        task: task,
        user: current_user,
        recipient: recipient,
        comment: comment_text,
        content_type: :text,
        commentable: annotation,
        attention_audience: :student
      )

      unless task_comment.save
        error!({ error: task_comment.errors.full_messages.to_sentence }, 400)
      end
    end

    SessionTracker.record_assessment_activity(
      action: 'add-comment',
      user: current_user,
      project: project,
      ip_address: request.ip,
      task: task
    )

    present annotation.reload.serialize, with: Grape::Presenters::Presenter
  end

  desc 'Update a tutor annotation and its linked task comment'
  params do
    optional :comment, type: String, desc: 'Updated comment text'
    optional :page_number, type: Integer, desc: 'Updated 1-based PDF page number'
    optional :x, type: Float, desc: 'Updated normalized X coordinate'
    optional :y, type: Float, desc: 'Updated normalized Y coordinate'
    optional :width, type: Float, desc: 'Updated normalized width'
    optional :height, type: Float, desc: 'Updated normalized height'
    optional :rects, type: Array, desc: 'Updated normalized highlight rectangles'
    optional :selected_text, type: String, desc: 'Updated selected text'
    optional :color, type: String, desc: 'Updated color'
  end
  put '/projects/:project_id/task_def_id/:task_definition_id/annotations/:id' do
    project = Project.find(params[:project_id])
    task_definition = project.unit.task_definitions.find(params[:task_definition_id])

    unless authorise?(current_user, project.unit, :provide_feedback)
      error!({ error: 'Not authorised to edit annotations for this submission' }, 403)
    end

    task = project.task_for_task_definition(task_definition)
    annotation = task.submission_annotations.find(params[:id])

    unless annotation.user_id == current_user.id
      error!({ error: 'You can only edit your own annotations' }, 403)
    end

    ActiveRecord::Base.transaction do
      annotation.page_number = params[:page_number] if params.key?(:page_number)
      annotation.x = params[:x] if params.key?(:x)
      annotation.y = params[:y] if params.key?(:y)
      annotation.width = params[:width] if params.key?(:width)
      annotation.height = params[:height] if params.key?(:height)
      annotation.selected_text = params[:selected_text] if params.key?(:selected_text)
      annotation.color = params[:color] if params.key?(:color)
      if params.key?(:rects)
        annotation.rects = params[:rects]&.map do |rect|
          {
            'x' => rect['x'].to_f,
            'y' => rect['y'].to_f,
            'width' => rect['width'].to_f,
            'height' => rect['height'].to_f
          }
        end
      end

      unless annotation.save
        error!({ error: annotation.errors.full_messages.to_sentence }, 400)
      end

      if params.key?(:comment)
        comment_text = params[:comment].to_s.strip
        error!({ error: 'Annotation comment cannot be empty' }, 400) if comment_text.blank?

        if annotation.task_comment.present?
          unless annotation.task_comment.update(comment: comment_text)
            error!({ error: annotation.task_comment.errors.full_messages.to_sentence }, 400)
          end
        end
      end
    end

    SessionTracker.record_assessment_activity(
      action: 'edit-comment',
      user: current_user,
      project: project,
      ip_address: request.ip,
      task: task
    )

    present annotation.reload.serialize, with: Grape::Presenters::Presenter
  end

  desc 'Delete a tutor annotation and its linked task comment'
  delete '/projects/:project_id/task_def_id/:task_definition_id/annotations/:id' do
    project = Project.find(params[:project_id])
    task_definition = project.unit.task_definitions.find(params[:task_definition_id])

    unless authorise?(current_user, project.unit, :provide_feedback)
      error!({ error: 'Not authorised to delete annotations for this submission' }, 403)
    end

    task = project.task_for_task_definition(task_definition)
    annotation = task.submission_annotations.find(params[:id])

    unless annotation.user_id == current_user.id || authorise?(current_user, task, :delete_other_comment)
      error!({ error: 'Not authorised to delete this annotation' }, 403)
    end

    annotation.destroy!

    SessionTracker.record_assessment_activity(
      action: 'delete-comment',
      user: current_user,
      project: project,
      ip_address: request.ip,
      task: task
    )

    present deleted: true, id: annotation.id
  end
end
