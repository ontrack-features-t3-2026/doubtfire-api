# Consultation booking

Tutors publish consultation times in a unit, and students book a place, for example to have the conversation a task in **Discuss** status needs.

## Data

- `consultation_slots`: unit, tutor, `starts_at`, `ends_at`, `capacity` (1 to 20), `location` (room or meeting link). At most 4 hours long, and must start in the future.
- `consultation_bookings`: slot, project (the student), optional task, optional note (200 characters).

## API

| Method | Path | Who |
|---|---|---|
| GET | `/api/units/:unit_id/consultation_slots` | Students and staff in the unit |
| POST | `/api/units/:unit_id/consultation_slots` | Tutors and convenors (only convenors can set `tutor_id` to someone else) |
| DELETE | `/api/units/:unit_id/consultation_slots/:id` | The slot's tutor, or a convenor; refused with 409 while it has bookings |
| POST | `/api/units/:unit_id/consultation_slots/:id/bookings` | Enrolled students, for themselves |
| DELETE | `/api/units/:unit_id/consultation_slots/:slot_id/bookings/:id` | The student who booked (until it starts), or the slot's tutor or a convenor |

Only upcoming slots are listed.

## Rules and security

- **Privacy:** staff see who booked each slot. Students only see the free places and their own booking, never other students' names or notes.
- **No overbooking:** booking locks the slot row, so two students cannot take the last place at the same time. A database unique index also stops the same student booking one slot twice.
- **One upcoming consultation per task**, so one student cannot fill a tutor's week with the same task.
- A task must be the student's own and from the same unit; students outside the unit get 403.
- Booked slots cannot be deleted, so a booking never disappears on a student without notice.
- Permissions: `get_consultation_slots` (students, tutors, convenors, admins) and `manage_consultations` (tutors, convenors, admins).

## Not in this PR

- The web pages (a follow-up web PR).
- Notifications or calendar invites when a booking is made or cancelled.
- Repeating slots ("every Tuesday at 2pm").
