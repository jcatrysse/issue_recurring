# several-schedules

Run 2026-12-26T13:59:55.098Z against http://127.0.0.1:3000.

| screenshot | user | URL | shows |
|---|---|---|---|
| ![](several-schedules-added.png) | manager | `/issues/650` | Two schedules on one issue: weekly from the first issue, every 3 days from the last recurrence |
| ![](several-schedules-reopen-refused-en.png) | manager | `/issues/650` | A schedule that reopens the issue next to those that copy it is refused (en) |
| ![](several-schedules-reopen-refused-nl.png) | manager | `/issues/650` | A schedule that reopens the issue next to those that copy it is refused (nl) |
| ![](several-schedules-last-recurrences.png) | manager | `/issues/650` | Each schedule with its own last recurrence |
| ![](several-schedules-recurrence-deleted.png) | manager | `/issues/650` | Last recurrence of the first schedule deleted: back to its own previous one, not to one of the second |
| ![](several-schedules-edited.png) | manager | `/issues/650` | First schedule edited: the list keeps its order |
| ![](several-schedules-schedule-deleted.png) | manager | `/issues/650` | First schedule deleted: its recurrences stay in the totals |
| ![](several-schedules-all-deleted.png) | manager | `/issues/650` | All recurrences of the second schedule deleted: it does not take over the one left of the deleted schedule |
| ![](several-schedules-reopened.png) | manager | `/issues/651` | An issue that its schedule has reopened |
| ![](several-schedules-reopened-deleted.png) | manager | `/projects/several/issues` | The issue is deleted, with its schedule |
