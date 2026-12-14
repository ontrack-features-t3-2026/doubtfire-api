# Posted to the task conversation when a tutor saves annotations, so the student
# is told (through the usual comment notification) that there is new feedback
# on their submission.
class TaskAnnotationComment < TaskComment
  before_create do
    self.content_type = :annotation
    self.attention_audience = :student
  end
end
