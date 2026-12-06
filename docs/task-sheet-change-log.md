# Task sheet change log

A staff-only record of how each task sheet changed over time. When a convenor
uploads a new task sheet, OnTrack keeps the old one and records a one-line
note on what changed, so the convenor and marking tutors can see the history.
Students do not see the history, the notes or any notification.

## How it works

- Every task sheet upload creates a `TaskSheetVersion` (1, 2, 3 ...). The
  newest version is the live task sheet.
- This covers single uploads (`POST .../task_sheet`) and bulk uploads from a
  zip (`import_task_files_from_zip`), which both go through
  `TaskDefinition#add_task_sheet`.
- When a sheet is replaced, the previous file is copied to
  `TaskFiles/TaskSheetVersions/<task_definition_id>/v<N>.pdf`.
- A sheet that existed before this change becomes version 1 the first time it
  is replaced.
- The replacement runs under a row lock on the task definition, and the new
  version row is created before the file is moved, so two uploads at once
  cannot leave the live sheet and its history out of step.
- Removing a task sheet keeps its history; deleting the task definition
  removes it.

## API

| Method | Route | Who | Notes |
|---|---|---|---|
| POST | `/units/:unit_id/task_definitions/:task_def_id/task_sheet` | Convenor (`:add_task_def`) | New optional `change_note` (one line, 200 characters max) |
| GET | `/units/:unit_id/task_definitions/:task_def_id/task_sheet_versions` | Teaching staff (`:get_students`: tutors, convenors, admins, auditors) | Newest first: `version`, `note`, `uploaded_at`, `uploaded_by`, `current`, `has_file` |
| GET | `/units/:unit_id/task_definitions/:task_def_id/task_sheet_versions/:version_number` | Teaching staff (`:get_students`) | Streams that version's PDF |

In production, the version download is also listed in
`PdfFileDownloadAuthorizationsController::ROUTES` with the same staff check,
so it can be served through Caddy's protected download route like the other
PDFs. The matching path also needs adding to the `pdfFileDownload` matcher in
doubtfire-deploy's `production/web/Caddyfile`.

## For the web

- Ask the convenor for the one-line note when they upload a task sheet and
  send it as `change_note`.
- Show the history to staff only, for example as a list in the task
  definition editor, using the `task_sheet_versions` endpoints.
