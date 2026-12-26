# delete-recurring-issues

Run 2026-12-26T03:10:36.644Z against http://127.0.0.1:3001.

| screenshot | user | URL | shows |
|---|---|---|---|
| ![](delete-recurring-issues-schedule.png) | reporter | `/issues/425` | User who may delete issues, not manage recurrences: the schedule with its last recurrence |
| ![](delete-recurring-issues-issue-deleted.png) | reporter | `/issues/425` | The last recurrence deleted: the schedule goes on from the one before |
| ![](delete-recurring-issues-projects-deleted.png) | admin | `/admin/projects` | Administrator: both projects with recurrences are gone |
