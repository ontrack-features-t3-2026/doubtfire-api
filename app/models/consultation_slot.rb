# frozen_string_literal: true

# A time a tutor is available for a one-on-one (or small group) consultation
# in a unit. Students book a place with a ConsultationBooking.
class ConsultationSlot < ApplicationRecord
  MAX_CAPACITY = 20
  MAX_DURATION = 4.hours
  LOCATION_MAX_LENGTH = 255

  belongs_to :unit, optional: false
  belongs_to :tutor, class_name: 'User', optional: false
  has_many :consultation_bookings, dependent: :destroy

  validates :starts_at, :ends_at, presence: true
  validates :capacity, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_CAPACITY }
  validates :location, length: { maximum: LOCATION_MAX_LENGTH }, allow_blank: true
  validate :ends_after_it_starts
  validate :not_too_long
  validate :starts_in_the_future, on: :create
  validate :tutor_teaches_the_unit

  scope :upcoming, ->(now = Time.zone.now) { where('consultation_slots.ends_at > ?', now) }
  scope :in_start_order, -> { order(:starts_at, :id) }

  def remaining_places
    [capacity - consultation_bookings.size, 0].max
  end

  def started?(now = Time.zone.now)
    starts_at <= now
  end

  # Staff see who booked. Students see only how many places are left and
  # their own booking, never other students.
  def serialize(staff:, project: nil)
    json = {
      id: id,
      starts_at: starts_at,
      ends_at: ends_at,
      location: location,
      capacity: capacity,
      remaining_places: remaining_places,
      tutor: { id: tutor.id, name: tutor.name }
    }

    if staff
      json[:bookings] = consultation_bookings.map(&:serialize)
    elsif project
      own = consultation_bookings.find { |booking| booking.project_id == project.id }
      json[:my_booking] = own&.serialize
    end

    json
  end

  private

  def ends_after_it_starts
    return if starts_at.blank? || ends_at.blank?

    errors.add(:ends_at, 'must be after the start time') unless ends_at > starts_at
  end

  def not_too_long
    return if starts_at.blank? || ends_at.blank?

    errors.add(:ends_at, 'must be within 4 hours of the start time') if ends_at - starts_at > MAX_DURATION
  end

  def starts_in_the_future
    return if starts_at.blank?

    errors.add(:starts_at, 'must be in the future') unless starts_at > Time.zone.now
  end

  def tutor_teaches_the_unit
    return if unit.nil? || tutor_id.nil?

    errors.add(:tutor, 'must teach this unit') unless unit.tutors.where(id: tutor_id).exists?
  end
end
