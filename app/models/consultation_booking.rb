# frozen_string_literal: true

# A student's place in a ConsultationSlot, optionally about one of their tasks.
class ConsultationBooking < ApplicationRecord
  NOTE_MAX_LENGTH = 200

  belongs_to :consultation_slot, optional: false
  belongs_to :project, optional: false
  belongs_to :task, optional: true

  validates :project_id, uniqueness: { scope: :consultation_slot_id, message: 'has already booked this slot' }
  validates :note, length: { maximum: NOTE_MAX_LENGTH }, allow_blank: true
  validate :student_is_enrolled_in_the_slots_unit
  validate :task_belongs_to_the_student
  validate :slot_has_not_started, on: :create
  validate :slot_has_a_free_place, on: :create
  validate :one_upcoming_booking_per_task, on: :create

  def serialize
    {
      id: id,
      project_id: project_id,
      student_name: project.student.name,
      task_id: task_id,
      task_definition_id: task&.task_definition_id,
      task_abbreviation: task&.task_definition&.abbreviation,
      note: note
    }
  end

  private

  def student_is_enrolled_in_the_slots_unit
    return if consultation_slot.nil? || project.nil?

    return if project.enrolled && project.unit_id == consultation_slot.unit_id

    errors.add(:project, 'must be enrolled in the unit this consultation is for')
  end

  def task_belongs_to_the_student
    return if task.nil? || project.nil?

    errors.add(:task, 'must be one of your own tasks') unless task.project_id == project_id
  end

  def slot_has_not_started
    return if consultation_slot.nil?

    errors.add(:base, 'This consultation has already started') if consultation_slot.started?
  end

  def slot_has_a_free_place
    return if consultation_slot.nil?

    taken = consultation_slot.consultation_bookings.where.not(id: id).count
    errors.add(:base, 'This consultation is full') if taken >= consultation_slot.capacity
  end

  def one_upcoming_booking_per_task
    return if task.nil?

    already = ConsultationBooking.joins(:consultation_slot)
                                 .where(task_id: task_id)
                                 .where('consultation_slots.ends_at > ?', Time.zone.now)
                                 .where.not(id: id)
                                 .exists?
    errors.add(:task, 'already has an upcoming consultation booked') if already
  end
end
