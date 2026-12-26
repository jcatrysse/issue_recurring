# spent-time-walk

Run 2026-12-26T00:42:38.511Z against http://127.0.0.1:3000.

| screenshot | user | URL | shows |
|---|---|---|---|
| ![](spent-time-walk-1-panel.png) | manager | `/issues/235` | Manager, from Projects > project > Issues > recurrence: totals of the series, both numbers are links |
| ![](spent-time-walk-1-issues-of-the-series.png) | manager | `/projects/walk-main/issues?c%5B%5D=status&c%5B%5D=subject&c%5B%5D=start_date&c%5B%5D=due_date&c%5B%5D=estimated_hours&c%5B%5D=spent_hours&recurrence_of=233&set_filter=1&status_id=%2A&t%5B%5D=estimated_hours&t%5B%5D=spent_hours` | Estimated time opens the issues of the series: estimated against spent time per recurrence, same totals |
| ![](spent-time-walk-1-spent-time.png) | manager | `/projects/walk-main/time_entries?issue.recurrence_of=233` | Spent time opens the time entries of the series: same total |
| ![](spent-time-walk-2-module-tab.png) | manager | `/projects/walk-main/recurrences` | Module tab: totals, estimated and spent time per recurring issue, Report top right with core's icon |
| ![](spent-time-walk-2-report.png) | manager | `/time_entries/report?columns=month&criteria%5B%5D=recurrence_of&issue.recurrence_of=233%7C241%7C244%7C247%7C249&spent_on=%3Et-365` | Report: hours per recurring issue and month, with core's own period filter |
| ![](spent-time-walk-3-deleted-first-schedule.png) | manager | `/projects/walk-main/recurrences` | One of two schedules deleted: the totals now stand with the other one, without a reload |
| ![](spent-time-walk-4-added.png) | manager | `/issues/246?tab=time_entries` | Issue page: a schedule added, the totals appear without a reload |
| ![](spent-time-walk-4-deleted.png) | manager | `/issues/246?tab=time_entries` | The schedule deleted again: the totals are gone, without a reload |
| ![](spent-time-walk-6-all-issues-grouped.png) | manager | `/issues?set_filter=1&sort=id%3Adesc&f%5B%5D=status_id&op%5Bstatus_id%5D=o&f%5B%5D=&c%5B%5D=project&c%5B%5D=tracker&c%5B%5D=status&c%5B%5D=priority&c%5B%5D=subject&c%5B%5D=assigned_to&c%5B%5D=updated_on&group_by=recurrence_of&t%5B%5D=` | All projects, grouped by "Recurrence of": the series of a project where the user may not view recurrences is not shown as one |
| ![](spent-time-walk-6-all-time-report.png) | manager | `/time_entries/report?set_filter=1&sort=spent_on%3Adesc&f%5B%5D=spent_on&op%5Bspent_on%5D=*&f%5B%5D=issue.recurrence_of&op%5Bissue.recurrence_of%5D=*&f%5B%5D=&group_by=&t%5B%5D=hours&t%5B%5D=&columns=year&criteria%5B%5D=recurrence_of&encoding=ISO-8859-1` | All projects, Spent time > Report with criterion "Recurrence of" |
| ![](spent-time-walk-7-no-estimates.png) | manager | `/projects/walk-no-estimate/recurrences` | A project whose tracker has no estimated time: no column and no total for it |
| ![](spent-time-walk-7-empty.png) | manager | `/projects/walk-empty/recurrences` | A project without schedules |
| ![](spent-time-walk-9-viewer-panel.png) | viewer | `/issues/245` | Without "View spent time", template not visible: its number without subject or link, estimated time of the visible issue |
| ![](spent-time-walk-9-viewer-module-tab.png) | viewer | `/projects/walk-main/recurrences` | The same member on the module tab: no spent time, no Report, nothing to delete |
| ![](spent-time-walk-11-non-member.png) | outsider | `/issues/253?tab=time_entries` | Non-member on a public project: no recurrences on the issue or in the menu |
| ![](spent-time-walk-12-dutch-panel.png) | dutch | `/issues/235` | The panel in Dutch |
| ![](spent-time-walk-12-dutch-module-tab.png) | dutch | `/projects/walk-main/recurrences` | The module tab in Dutch |
