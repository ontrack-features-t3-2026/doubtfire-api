# Submission annotations (Part A: design, migration and API)

Staff can place **pins** on a student's submitted PDF. Each pin has a page,
a position on the page, a linked comment and an author. This document covers
the data model and API; the tutor view (Part B) and student view (Part C)
build on it in doubtfire-web.

## Rules

- **A pin belongs to one submitted PDF.** When a pin is created it copies the
  task's `file_uploaded_at` into `pdf_uploaded_at`. That timestamp identifies
  the PDF version.
- **A resubmission starts a clean page.** Each new upload gives the task a new
  `file_uploaded_at`, so the current PDF has no pins until staff add them.
- **Old pins stay with the old PDF.** They are never moved or deleted by a
  resubmission and can still be read with `version=all` or by timestamp.
- **Only staff place pins.** Creating a pin needs the project `:assess`
  permission. Anyone who can `:get` the project (the student and their
  teaching staff) can read them.
- **Only the author can move or delete a pin**, and only while it is on the
  current PDF. Deleting a pin deletes its comment; deleting the comment
  deletes its pin.

## Data model

`submission_annotations`

| Column | Type | Notes |
|---|---|---|
| `task_id` | bigint, required | The task the PDF belongs to |
| `user_id` | bigint, required | The author |
| `task_comment_id` | bigint, unique | The linked comment |
| `pdf_uploaded_at` | datetime, required | The PDF version (copied from `tasks.file_uploaded_at`) |
| `page` | integer, required | 1-based page number |
| `x`, `y` | decimal(7,6), required | Position as a fraction of the page width and height (0 to 1), from the top-left corner |

Positions are stored as fractions so a pin lands in the same place whatever
the zoom level or screen size the PDF is shown at.

## API

All routes are under `/api/projects/:project_id/task_def_id/:task_definition_id/submission_annotations`.

| Method | Route | Who | Body / query |
|---|---|---|---|
| GET | `/` | Student or staff | `version`: `current` (default), `all`, or an ISO 8601 `pdf_uploaded_at` |
| POST | `/` | Staff | `page`, `x`, `y`, `comment` |
| PUT | `/:id` | The author, current PDF only | any of `page`, `x`, `y` |
| DELETE | `/:id` | The author, current PDF only | |

Each pin is returned as:

```json
{
  "id": 12,
  "task_id": 345,
  "pdf_uploaded_at": "2026-12-03T10:15:00.000+11:00",
  "page": 2,
  "x": 0.25,
  "y": 0.75,
  "author": { "id": 7, "name": "Jane Tutor" },
  "task_comment_id": 991,
  "comment": "Check this paragraph",
  "current": true,
  "created_at": "...",
  "updated_at": "..."
}
```

## Open questions for Parts B and C

- **Group tasks:** pins are stored per task. Each group member's task has its
  own `file_uploaded_at`, so a pin placed on one member's PDF is not shown to
  the others yet. If Parts B/C need shared group pins, key them by the group
  submission instead.
- **PDF viewer library:** the API does not depend on one. The web client only
  needs to convert a click into a page number and fractions of the page size.
