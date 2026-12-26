# several-schedules

Run 2026-12-26T13:11:34.124Z against http://127.0.0.1:3000.

| screenshot | user | URL | shows |
|---|---|---|---|
| ![](several-schedules-added.png) | manager | `/issues/565` | Two schedules on one issue: weekly from the first issue, every 3 days from the last recurrence |
| ![](several-schedules-last-recurrences.png) | manager | `/issues/565` | Each schedule with its own last recurrence |
| ![](several-schedules-recurrence-deleted.png) | manager | `/issues/565` | Last recurrence of the first schedule deleted: back to its own previous one, not to one of the second |
| ![](several-schedules-edited.png) | manager | `/issues/565` | First schedule edited: the list keeps its order |
| ![](several-schedules-schedule-deleted.png) | manager | `/issues/565` | First schedule deleted: its recurrences stay in the totals |
| ![](several-schedules-all-deleted.png) | manager | `/issues/565` | All recurrences of the second schedule deleted: it does not take over the one left of the deleted schedule |
| ![](several-schedules-reopened.png) | manager | `/issues/566` | An issue that its schedule has reopened |
| ![](several-schedules-reopened-deleted.png) | manager | `/projects/several/issues` | The issue is deleted, with its schedule |
