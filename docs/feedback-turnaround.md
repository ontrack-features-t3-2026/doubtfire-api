# Feedback turnaround by tutorial

Staff can see how quickly feedback is given in each tutorial of a unit. It helps a
convenor spot an overloaded tutor.

## API

| Method | Path | Who | Returns |
|---|---|---|---|
| GET | `/api/units/:id/feedback_turnaround` | Staff with `:download_stats` (tutors, convenors, admins, auditors). Students get 403. | One row per tutorial |

Optional parameter: `assessed_since` (date/time). Only feedback given on or after it is counted
in `assessed_count` and `average_turnaround_days`.

Each row:

| Field | Meaning |
|---|---|
| `tutorial_id`, `tutorial_abbreviation`, `tutor_name` | The tutorial and its tutor (`null` for students with no tutorial) |
| `waiting_count` | Tasks of enrolled students that are Ready for Feedback now |
| `average_waiting_days`, `longest_waiting_days` | How long those tasks have waited so far |
| `assessed_count` | Tasks whose latest submission has been assessed |
| `average_turnaround_days` | Average days from that submission to its assessment (`null` if none) |

## How days are counted

The same way as the inbox and the "tasks awaiting feedback" CSV (`Task#days_awaiting_feedback`):
teaching breaks for the student's campus do not count.

## Limits

- A task keeps only its latest `submission_date` and `assessment_date`, so turnaround covers each
  task's most recent feedback, not every resubmission.
- A task assessed without a submission (where `Task#assess` sets both dates to the same time) is
  not counted.

## Relation to existing analytics

The unit Analytics page already has "Days Awaiting Feedback by Tutor" (tasks waiting now). This
endpoint adds what it doesn't show: per-tutorial counts and the average turnaround of feedback
already given.
