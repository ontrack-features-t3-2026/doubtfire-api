require 'grape'

# Consultation booking: teaching staff publish times, students book one.
class ConsultationsApi < Grape::API
  helpers AuthenticationHelpers
  helpers AuthorisationHelpers

  before do
    authenticated?
  end

  helpers do
    def consultation_staff?(unit)
      authorise?(current_user, unit, :manage_consultations)
    end

    # Convenors and admins can manage any slot in the unit; a tutor only their own.
    def can_manage_slot?(unit, slot)
      consultation_staff?(unit) && (slot.tutor_id == current_user.id || authorise?(current_user, unit, :employ_staff))
    end

    def consultation_slots_for(unit)
      unit.consultation_slots
          .includes(:tutor, consultation_bookings: [{ project: :user }, { task: :task_definition }])
    end
  end

  desc 'List the upcoming consultation slots in a unit',
       detail: 'Staff see who has booked each slot. Students see free places and their own booking only.'
  params do
    requires :unit_id, type: Integer, desc: 'The unit'
  end
  get '/units/:unit_id/consultation_slots' do
    unit = Unit.find(params[:unit_id])
    unless authorise?(current_user, unit, :get_consultation_slots)
      error!({ error: 'You cannot view consultation times for this unit' }, 403)
    end

    staff = consultation_staff?(unit)
    project = staff ? nil : unit.active_projects.find_by(user_id: current_user.id)

    consultation_slots_for(unit).upcoming.in_start_order.map { |slot| slot.serialize(staff: staff, project: project) }
  end

  desc 'Publish a consultation slot (teaching staff only)'
  params do
    requires :unit_id, type: Integer, desc: 'The unit'
    requires :starts_at, type: DateTime, desc: 'When the consultation starts'
    requires :ends_at, type: DateTime, desc: 'When the consultation ends'
    optional :capacity, type: Integer, default: 1, desc: 'How many students can book it'
    optional :location, type: String, desc: 'Room or meeting link'
    optional :tutor_id, type: Integer, desc: 'Who runs it. Defaults to you; only convenors can choose another tutor'
  end
  post '/units/:unit_id/consultation_slots' do
    unit = Unit.find(params[:unit_id])
    error!({ error: 'Only teaching staff can publish consultation times' }, 403) unless consultation_staff?(unit)

    tutor_id = params[:tutor_id] || current_user.id
    if tutor_id != current_user.id && !authorise?(current_user, unit, :employ_staff)
      error!({ error: 'Only convenors can publish consultation times for another tutor' }, 403)
    end

    slot = unit.consultation_slots.new(
      tutor_id: tutor_id,
      starts_at: params[:starts_at],
      ends_at: params[:ends_at],
      capacity: params[:capacity],
      location: params[:location]
    )
    error!({ error: slot.errors.full_messages.join('. ') }, 422) unless slot.save

    status 201
    slot.serialize(staff: true)
  end

  desc 'Remove a consultation slot that nobody has booked'
  params do
    requires :unit_id, type: Integer, desc: 'The unit'
    requires :id, type: Integer, desc: 'The slot'
  end
  delete '/units/:unit_id/consultation_slots/:id' do
    unit = Unit.find(params[:unit_id])
    slot = unit.consultation_slots.find(params[:id])
    error!({ error: 'You cannot remove this consultation time' }, 403) unless can_manage_slot?(unit, slot)

    if slot.consultation_bookings.exists?
      error!({ error: 'Students have booked this time. Cancel their bookings first.' }, 409)
    end

    slot.destroy!
    true
  end

  desc 'Book a place in a consultation slot (students, for themselves)'
  params do
    requires :unit_id, type: Integer, desc: 'The unit'
    requires :id, type: Integer, desc: 'The slot'
    optional :task_definition_id, type: Integer, desc: 'The task you want to discuss'
    optional :note, type: String, desc: 'What you would like to talk about'
  end
  post '/units/:unit_id/consultation_slots/:id/bookings' do
    unit = Unit.find(params[:unit_id])
    slot = unit.consultation_slots.find(params[:id])
    project = unit.active_projects.find_by(user_id: current_user.id)
    if project.nil? || !authorise?(current_user, project, :make_submission)
      error!({ error: 'Only students enrolled in this unit can book a consultation' }, 403)
    end

    task = nil
    if params[:task_definition_id].present?
      task_definition = unit.task_definitions.find(params[:task_definition_id])
      task = project.task_for_task_definition(task_definition)
    end

    # Lock the slot so two students cannot take its last place at the same time
    booking = slot.with_lock do
      new_booking = slot.consultation_bookings.new(project: project, task: task, note: params[:note])
      new_booking.save
      new_booking
    end
    error!({ error: booking.errors.full_messages.join('. ') }, 422) unless booking.persisted?

    status 201
    slot.reload.serialize(staff: false, project: project)
  end

  desc 'Cancel a booking',
       detail: 'Students can cancel their own booking until the consultation starts. Staff can cancel any booking on their slots.'
  params do
    requires :unit_id, type: Integer, desc: 'The unit'
    requires :slot_id, type: Integer, desc: 'The slot'
    requires :id, type: Integer, desc: 'The booking'
  end
  delete '/units/:unit_id/consultation_slots/:slot_id/bookings/:id' do
    unit = Unit.find(params[:unit_id])
    slot = unit.consultation_slots.find(params[:slot_id])
    booking = slot.consultation_bookings.find(params[:id])

    staff = can_manage_slot?(unit, slot)
    own = booking.project.user_id == current_user.id
    error!({ error: 'You cannot cancel this booking' }, 403) unless staff || own
    error!({ error: 'This consultation has already started' }, 422) if !staff && slot.started?

    booking.destroy!
    true
  end
end
