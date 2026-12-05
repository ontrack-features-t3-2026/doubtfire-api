# Task sheet change log

When a convenor uploads a new task sheet, OnTrack now keeps the old one,
records a one-line note on what changed, tells enrolled students, and lets
anyone in the unit open earlier versions.

## How it works

- Every upload through `POST /api/units/:unit_id/task_definitions/:task_def_id/task_sheet`
  creates a `TaskSheetVersion` (1, 2, 3 ...). The newest version is the live
  task sheet.
- When a sheet is replaced, the previous file is copied to
  `TaskFiles/TaskSheetVersions/<task_definition_id>/v<N>.pdf` and every
  enrolled student gets an in-app notification:
  "Task sheet updated: 1.1P Hello World", "Updated (5 Dec 2026): Fixed the due date".
- A sheet that existed before this change becomes version 1 the first time it
  is replaced.
- Removing a task sheet keeps its history.

## API

| Method | Route | Who | Notes |
|---|---|---|---|
| POST | `/task_sheet` | Convenor | New optional `change_note` (one line, 200 characters max) |
| GET | `/task_sheet_versions` | Anyone in the unit | Newest first: `version`, `note`, `uploaded_at`, `uploaded_by`, `current`, `has_file` |
| GET | `/task_sheet_versions/:version` | Anyone in the unit | Streams that version's PDF |

`TaskDefinitionEntity` now also returns `task_sheet_updated_at` and
`task_sheet_update_note` (only once a sheet has been replaced), so the web can
show "Updated (date): note" on the task with a link to the versions.

## For the web

- Ask the convenor for the one-line note when they replace an existing sheet
  and send it as `change_note`.
- Show "Updated (date): note" from `task_sheet_updated_at` and
  `task_sheet_update_note`, with a link to the previous version.

## Not covered yet

- Uploading task sheets in bulk from a zip (`import_task_files_from_zip`)
  replaces files directly and does not record versions or notify students.
- Notifications use the existing in-app `communication_email` kind. A
  dedicated kind, with its own email template and setting, could follow.
