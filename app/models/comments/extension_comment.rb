class ExtensionComment < TaskComment
  belongs_to :assessor, class_name: 'User', optional: true

  def serialize(user)
    json = super(user)
    json[:granted] = extension_granted
    json[:assessed] = date_extension_assessed.present?
    json[:date_assessed] = date_extension_assessed
    json[:weeks_requested] = extension_weeks
    json[:extension_response] = extension_response
    json[:task_status] = task.status
    if user == project.student || %i[tutor convenor admin].include?(project.user_role(user))
      json[:previous_request_count] = previous_request_count
      json[:previous_granted_count] = previous_granted_count
    end
    json
  end

  def previous_request_count
    previous_requests.count
  end

  # How many of those earlier requests staff granted (pending and denied ones are not counted).
  def previous_granted_count
    previous_requests.where(extension_granted: true).count
  end

  # Earlier requests by this student in the same unit, across task definitions.
  def previous_requests
    ExtensionComment.joins(:task)
                    .where(tasks: { project_id: project.id }, user_id: project.user_id)
                    .where('task_comments.id < ?', id)
  end

  def assessed?
    self.date_extension_assessed.present?
  end

  # Make sure we can access super's version of mark_as_read for assess extension
  alias :super_mark_as_read :mark_as_read

  # Do not let the recipient tutor mark the request as read before assessing it.
  def mark_as_read(user)
    super if assessed? || user == project.student || user != recipient
  end

  def assess_extension(user, granted, automatic = false)
    if self.assessed?
      self.errors[:extension] << 'has already been assessed'
      return false
    end

    self.assessor = user
    self.date_extension_assessed = Time.zone.now
    self.extension_granted = granted && self.task.can_apply_for_extension?

    if self.extension_granted
      self.task.grant_extension(user, extension_weeks)
      if automatic
        self.extension_response = "Time extended to #{self.task.due_date.strftime('%a %b %e')}"
      else
        self.extension_response = "Extension granted to #{self.task.due_date.strftime('%a %b %e')}"
      end
    elsif !self.task.can_apply_for_extension? && granted
      self.extension_response = "Extension cannot be granted as deadline has been reached"
      errors[:extension] << 'cannot be granted as deadline has been reached'
    else
      self.extension_response = "Extension rejected"
    end

    # Now make sure to read it by the main tutor - even if assessed by someone else
    super_mark_as_read(project.tutor_for(task.task_definition))
    save!
  end
end
