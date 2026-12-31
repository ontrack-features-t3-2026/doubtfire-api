require 'test_helper'

class ConsultationsApiTest < ActiveSupport::TestCase
  include Rack::Test::Methods
  include TestHelpers::AuthHelper
  include TestHelpers::JsonHelper

  def app
    Rails.application
  end

  def setup
    @unit = FactoryBot.create(:unit, student_count: 3, task_count: 1, unenrolled_student_count: 0,
                                     part_enrolled_student_count: 0, inactive_student_count: 0)
    @convenor = @unit.main_convenor_user
    @tutor = FactoryBot.create(:user, :tutor)
    @unit.employ_staff(@tutor, Role.tutor)
    @students = @unit.active_projects.order(:id).to_a
    @task_definition = @unit.task_definitions.first
  end

  def teardown
    @unit.destroy!
  end

  def publish_slot(user: @tutor, starts_in: 1.day, length: 30.minutes, capacity: 1, extra: {})
    add_auth_header_for user: user
    starts_at = Time.zone.now + starts_in
    post_json "/api/units/#{@unit.id}/consultation_slots",
              { starts_at: starts_at.iso8601, ends_at: (starts_at + length).iso8601, capacity: capacity,
                location: 'Room 2.01' }.merge(extra)
  end

  def book(project, slot_id, task_definition: nil, note: nil)
    add_auth_header_for user: project.student
    body = {}
    body[:task_definition_id] = task_definition.id if task_definition
    body[:note] = note if note
    post_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings", body
  end

  def list_as(user)
    add_auth_header_for user: user
    get "/api/units/#{@unit.id}/consultation_slots"
    assert_equal 200, last_response.status, last_response_body.inspect
    last_response_body
  end

  def test_tutor_publishes_a_slot_and_students_can_see_it
    publish_slot(capacity: 2)
    assert_equal 201, last_response.status, last_response_body.inspect
    assert_equal 2, last_response_body['remaining_places']
    assert_equal @tutor.id, last_response_body['tutor']['id']

    slots = list_as(@students.first.student)
    assert_equal 1, slots.length
    assert_equal 'Room 2.01', slots.first['location']
    assert_nil slots.first['my_booking']
    assert_not slots.first.key?('bookings'), 'Students must not see the list of bookings'
  end

  def test_only_staff_can_publish_and_only_convenors_for_another_tutor
    publish_slot(user: @students.first.student)
    assert_equal 403, last_response.status

    other_tutor = FactoryBot.create(:user, :tutor)
    @unit.employ_staff(other_tutor, Role.tutor)

    publish_slot(user: @tutor, extra: { tutor_id: other_tutor.id })
    assert_equal 403, last_response.status, 'A tutor must not publish times for another tutor'

    publish_slot(user: @convenor, extra: { tutor_id: other_tutor.id })
    assert_equal 201, last_response.status, last_response_body.inspect
    assert_equal other_tutor.id, last_response_body['tutor']['id']
  end

  def test_slot_times_and_capacity_are_validated
    publish_slot(length: -30.minutes)
    assert_equal 422, last_response.status

    publish_slot(starts_in: -1.hour)
    assert_equal 422, last_response.status

    publish_slot(length: 5.hours)
    assert_equal 422, last_response.status

    publish_slot(capacity: 0)
    assert_equal 422, last_response.status

    assert_equal 0, @unit.consultation_slots.count
  end

  def test_student_books_a_slot_for_a_task_and_staff_see_who_booked
    publish_slot
    slot_id = last_response_body['id']

    book(@students.first, slot_id, task_definition: @task_definition, note: 'Discuss my report')
    assert_equal 201, last_response.status, last_response_body.inspect
    assert_equal 0, last_response_body['remaining_places']
    assert_equal @task_definition.id, last_response_body['my_booking']['task_definition_id']

    staff_view = list_as(@tutor).first
    assert_equal 1, staff_view['bookings'].length
    assert_equal @students.first.student.name, staff_view['bookings'].first['student_name']
    assert_equal 'Discuss my report', staff_view['bookings'].first['note']

    other_view = list_as(@students.second.student).first
    assert_nil other_view['my_booking']
    assert_not other_view.key?('bookings')
    assert_not last_response.body.include?(@students.first.student.name),
               "Another student's name must never be sent to a student"
  end

  def test_a_full_slot_and_a_second_booking_are_refused
    publish_slot(capacity: 1)
    slot_id = last_response_body['id']

    book(@students.first, slot_id)
    assert_equal 201, last_response.status, last_response_body.inspect

    book(@students.first, slot_id)
    assert_equal 422, last_response.status, 'The same student must not book a slot twice'

    book(@students.second, slot_id)
    assert_equal 422, last_response.status, 'A full slot must not take another booking'
    assert_match(/full/i, last_response_body['error'])

    assert_equal 1, ConsultationBooking.where(consultation_slot_id: slot_id).count
  end

  def test_only_one_upcoming_booking_per_task
    publish_slot(starts_in: 1.day)
    first_slot = last_response_body['id']
    publish_slot(starts_in: 2.days)
    second_slot = last_response_body['id']

    book(@students.first, first_slot, task_definition: @task_definition)
    assert_equal 201, last_response.status, last_response_body.inspect

    book(@students.first, second_slot, task_definition: @task_definition)
    assert_equal 422, last_response.status, 'A task should have one upcoming consultation at a time'

    book(@students.first, second_slot)
    assert_equal 201, last_response.status, 'A booking not about that task is still fine'
  end

  def test_students_outside_the_unit_and_staff_cannot_book
    publish_slot
    slot_id = last_response_body['id']

    other_unit = FactoryBot.create(:unit, student_count: 1, task_count: 0, unenrolled_student_count: 0,
                                          part_enrolled_student_count: 0, inactive_student_count: 0)
    outsider = other_unit.active_projects.first
    add_auth_header_for user: outsider.student
    post_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings", {}
    assert_equal 403, last_response.status

    add_auth_header_for user: @tutor
    post_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings", {}
    assert_equal 403, last_response.status, 'Staff book nothing for themselves'

    other_task = FactoryBot.create(:unit, student_count: 0, task_count: 1, unenrolled_student_count: 0,
                                          part_enrolled_student_count: 0, inactive_student_count: 0)
    book(@students.first, slot_id, task_definition: other_task.task_definitions.first)
    assert_equal 404, last_response.status, 'A task from another unit must not be accepted'

    assert_equal 0, ConsultationBooking.count
    other_unit.destroy!
    other_task.destroy!
  end

  def test_cancelling_bookings
    publish_slot(capacity: 2)
    slot_id = last_response_body['id']
    book(@students.first, slot_id)
    first_booking = last_response_body['my_booking']['id']
    book(@students.second, slot_id)
    second_booking = last_response_body['my_booking']['id']

    add_auth_header_for user: @students.second.student
    delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings/#{first_booking}"
    assert_equal 403, last_response.status, "A student must not cancel someone else's booking"

    delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings/#{second_booking}"
    assert_equal 200, last_response.status, last_response_body.inspect

    travel_to Time.zone.now + 1.day + 5.minutes do
      add_auth_header_for user: @students.first.student
      delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings/#{first_booking}"
      assert_equal 422, last_response.status, 'Students cannot cancel once the consultation has started'

      add_auth_header_for user: @tutor
      delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings/#{first_booking}"
      assert_equal 200, last_response.status, last_response_body.inspect
    end

    assert_equal 0, ConsultationBooking.where(consultation_slot_id: slot_id).count
  end

  def test_a_booked_slot_cannot_be_removed_and_tutors_only_remove_their_own
    publish_slot
    slot_id = last_response_body['id']
    book(@students.first, slot_id)
    booking_id = last_response_body['my_booking']['id']

    add_auth_header_for user: @tutor
    delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}"
    assert_equal 409, last_response.status, 'A slot with bookings must not disappear on students'

    other_tutor = FactoryBot.create(:user, :tutor)
    @unit.employ_staff(other_tutor, Role.tutor)
    add_auth_header_for user: other_tutor
    delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings/#{booking_id}"
    assert_equal 403, last_response.status, "A tutor must not cancel bookings on another tutor's slot"

    add_auth_header_for user: @tutor
    delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}/bookings/#{booking_id}"
    assert_equal 200, last_response.status

    add_auth_header_for user: other_tutor
    delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}"
    assert_equal 403, last_response.status

    add_auth_header_for user: @tutor
    delete_json "/api/units/#{@unit.id}/consultation_slots/#{slot_id}"
    assert_equal 200, last_response.status
    assert_not ConsultationSlot.exists?(slot_id)
  end

  def test_past_slots_are_not_listed
    publish_slot(starts_in: 1.hour)

    travel_to Time.zone.now + 2.hours do
      assert_empty list_as(@students.first.student)
    end
  end
end
