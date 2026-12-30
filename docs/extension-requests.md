# Extension requests

Extensions use the existing request and assessment endpoints. No migration is required.

## Group grants

Automatic grants and staff approvals update the requesting task and the tasks of the student's current, enrolled group members. This works before the first submission. A member's longer allowance is preserved, and each task still uses its own extension limit. Former group members and unenrolled students are excluded.

The grant runs in a transaction. Requesting an extension does not create a group submission or set a submission date. Individual tasks and units with flexible dates keep their existing rules.

## Previous requests

Extension comment JSON includes `previous_request_count` and `previous_granted_count` for the task's owner and authorised staff. `previous_granted_count` is how many of those earlier requests staff granted; pending and denied requests are not counted. It counts earlier requests authored by that student in the same unit/project, across task definitions. The current request, staff-created grants, other students and other units are excluded. Earlier requests count whether they are pending, granted or denied.

The count uses earlier stored comment IDs, so later requests do not increase the number on an older request. Deleting earlier requests or their tasks can reduce this derived count; it is not an immutable audit snapshot.

Other group students can read shared extension comments, but the field is omitted for them. The frontend displays the count only to staff and hides it when the API has not provided it.

## Staff inbox

An extension comment cannot bring a task into the staff inbox until the task has a submission date. It remains available through Explorer. After submission, an unread request can bring the task into the inbox.

Other inbox reasons, including help requests, unread ordinary comments and pins, are not removed. The submission rule is specific to extension comments in the inbox query; Explorer continues to include requests made before submission.

## Verification

Use a separate seeded test database, then run the relevant tests in the development container:

```bash
DF_TEST_DB_DATABASE=doubtfire_extension_tests RAILS_ENV=test bundle exec rails test \
  test/api/comments/extension_group_regression_test.rb \
  test/api/comments/extension_history_regression_test.rb \
  test/api/comments/extension_inbox_regression_test.rb \
  test/api/comments/extension_test.rb \
  test/models/group_test.rb \
  test/models/comment_read_cursor_test.rb \
  test/api/units/feedback_test.rb
```

For a browser check with synthetic local accounts:

1. Disable automatic approval for a test unit. As a student, request an extension on an unsubmitted group task.
2. As staff, confirm it is absent from Inbox but visible in Explorer, showing zero previous requests.
3. Grant it and confirm every current member receives the allowance without a submission being created.
4. Make another request. Confirm it shows one previous request while the first still shows zero.
5. Submit the task and confirm the pending request can now appear in Inbox.
