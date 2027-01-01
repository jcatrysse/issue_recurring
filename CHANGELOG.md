# Changelog

## 1.8.0-geoxyz [unreleased] (GEOxyz, Redmine 7)

Requires Redmine 7.0 (Rails 8.1); does not run on Redmine 5.1 any more.
Run `rake redmine:plugins:migrate NAME=issue_recurring` after the upgrade: there are new columns.

Changed behaviour:
* a recurrence is created on its own start date (due date if there is no start date). Until now the next one was created as soon as the previous one had started, for a yearly schedule almost a year too early. This applies to all schedules, existing ones included; schedules based on the closing of an issue and _reopen_ schedules now wait for the new date too. Issues that have already been created stay as they are
* monthly and yearly schedules based on the last recurrence keep to the planned day when they are delayed. Until now the dates after the first recurrence were calculated from the delayed date: _3rd Thursday, delayed by 2 days_ went on as _3rd Saturday_. The next dates of such schedules can move, mostly by a few days; the form shows them in its preview. Daily and weekly schedules keep their dates
* the issue page shows the panel _Recurrences_ only when there is something in it; _Add recurrence_ is in the "..." menu of the issue until then
* the delay counts once when a schedule based on the last recurrence after its close date passes over periods, not once for each of them
* a schedule that reopens an issue cannot be combined with schedules that copy it: reopening moves the dates of the issue, and the copying schedules stopped without a message. Existing combinations go on as before until one of them is edited

New features:
* number of days ahead per schedule: 14 creates each recurrence 14 days before its start date; 0 (default, also for existing schedules) creates it on the date itself. Setting _Renew ahead_ remains as a minimum for all schedules: the earlier of the two days counts
* form with a label and plain words for each option, and a preview of next dates with the day each issue is going to be created
* the day of creation is shown for predicted recurrences on the issue page and in the list of recurrences
* spent and estimated time of a recurring issue over all its recurrences: totals on the issue page and in the list of recurrences, with links to the issues and time entries behind them; filter, column and group _Recurrence of_ in the lists of issues and of spent time, and as criterion of the spent time report. Shown to users who may view recurrences in the project of the recurring issue; hours only as far as the user may view them
* Dutch, French and German translations; Spanish completed, with names for the module and permissions

Fixes:
* runs on Redmine 7 / Rails 8.1 (`enum` syntax, `Redmine::I18n` in the model, test fixtures)
* relations of an issue reopened by its recurrence are no longer deleted (regression of 1.7.2)
* success notices after adding, editing or deleting a recurrence are shown again (lost with the removal of `base.js.erb`)
* `rake redmine:issue_recurring:renew_all` waits for queued webhook jobs, so Redmine 7 webhooks of renewed issues are not lost
* a date or count limit changed to one the schedule has already passed ends the schedule; it gave an error on the issue page, on the list of recurrences and in `renew_all`
* `renew_all` goes on with the other schedules, of the same issue too, when one of them cannot be renewed; it names the issue and still ends with the error
* a schedule that has become invalid, for example because its due date was removed from the issue, no longer stops the other schedules of that issue
* an unknown option, a number above 9999 or an impossible date in a request gives a validation error instead of an internal server error
* a new recurrence no longer offers an end date before today when it starts from a fixed date in the past; it was refused after that
* the recurrence form shows the chosen option in full below its field when the screen is too narrow for it
* a project with recurrences, and the last recurrence of a schedule, can be deleted by whoever may delete them; the right to manage recurrences is not needed for that
* deleting a schedule needs the right to edit the issue, like adding and editing one
* deleting a schedule asks for confirmation
* dates of recurrences counted from a start or due date that redmine_issue_field_visibility hides from the user are not shown
* deleting the last recurrence of a schedule no longer makes a subtask copied along, or a recurrence of another schedule, the last one. The schedule that made a recurrence is stored with it from now on; for an issue with several schedules it is known of the existing recurrences for the last one of each schedule only
* an issue that has been reopened by its schedule can be deleted; it was refused with an empty page (409)
* the schedules of an issue keep their order on the issue page after one of them is edited or renewed
* the buttons of a schedule stay on a narrow screen when several of its recurrences are due
* the recurrence form no longer offers a schedule from the planned dates for an issue without dates, saving it was refused
* error messages in the recurrence form and its preview name the field: _Repeat every must be greater than 0_
* edit, delete and add icons on Redmine 7 (SVG sprite)
* rake files no longer boot the application when loaded; `redmine:plugins:test:migration` works on Rails 8
* `db:schema:load` / `db:test:prepare` restore the plugin's migration versions again (Rails 7.1+)

## 1.8 [coming soon]

New features:
* recurrence editing ([#11](https://it.michalczyk.pro/issues/11))
* successful operations on issue page confirmed by flash messages
* enabled _copy_ recurrences based on fixed date (previously only _reopen_ was allowed) ([#36](https://it.michalczyk.pro/issues/36))

Improvements:
* migration and system tests ([#16](https://it.michalczyk.pro/issues/16))
* reworded 'in-place' to 'reopen' for better understanding

Fixes:
* email notifications not delivered after recurrence renewal by cron task ([#42](https://it.michalczyk.pro/issues/42))
* handling of recurrences based on fixed date when limit is set could generate errors ([#48](https://it.michalczyk.pro/issues/48))
* removed obsolete `base.js.erb` layout that interfered with Redmine admin pages

## 1.7.2 [2025-10-31]

Improvements:
* added plugin setting to copy selected issue relations when creating recurrences
* prevented relation copying from creating self-referential "copied to" links

## 1.7 [2022-10-21]

New features:
* Redmine versions supported: 4.2 and 5.0 ([#28](https://it.michalczyk.pro/issues/28), [#34](https://it.michalczyk.pro/issues/34))
* obsolete Redmine versions: 3.4, 4.0
* more than one future recurrence for fixed schedules can be created by setting
  renew ahead period ([#27](https://it.michalczyk.pro/issues/27))
* Bulgarian translation, thanks to [jwalkerbg](https://github.com/jwalkerbg)

Improvements:
* when previous assignee is no longer assignable (e.g. due to account being
  blocked or any other reason recognized by Redmine) and ```keep_assignee``` setting
  is used, default Redmine assignment applies and warning is recorded in
  issue's note ([#26](https://it.michalczyk.pro/issues/26))
* when author of new recurrence is given in settings and user does not exist
  (e.g. he because was deleted in the meantime), author is set to that of
  reference issue and warning is recorded in issue's note
* it is now possible to specify Anonymous user as the author of new
  recurrences in plugin settings
 
Fixes:
* formatting of warning messages in journal
* migrations no longer depend on model, which caused some of them to
  fail on upgrade ([#35](https://it.michalczyk.pro/issues/35))

## 1.6 [2020-04-11]

* upgraded wording of anchor modes in recurrence form
* added new value for option specifying whether to add journal for new recurrence; now journal can not only be enabled/diabled, but also enabled selectively for _in-place_ recurrences; if you use this option, you can eliminate email notifications on (less important) journal updates on reference issues with _copy_ recurrences, while still getting notifications on: a) new issues created from _copy_ recurrences and b) journal updates on issues with _in-place_ recurrences ([#24](https://it.michalczyk.pro/issues/24))
* issue recurrence schemes are now copied along with issue, regardless of whether you copy individual issues or projects; this behavior can be controlled by plugin setting ([#21](https://it.michalczyk.pro/issues/21)); if recurrence copy fails on project copy (e.g. because issue recurring module is not enabled for project) it is silently ignored; if recurrence copy fails on issue (e.g. because required issue date has been removed) - issue copy is aborted and error reported

## 1.5 [2019-11-29]

* properly handling parent attribute of recurred issue
* reporting in-place recurrence without subtasks as invalid if issue dates are derived from children (previously it was possible to create such recurrence, though it wouldn't recur properly)

## 1.4 [2019-08-19]

* added Spanish translation, thanks to [lupa18](https://github.com/lupa18/)
* introduced order independent recurrence scheduling when there is more than 1 recurrence schedule assigned to issue; this is rare configuration and situations where order does really matter are even more rare (e.g. when there is non-inplace and inplace schedule or when there are multiple inplace schedules)
* fixed display of _Next_ recurrence dates; _Next_ dates show what recurrences will be created if the renewal process is executed _now_
* added display of _Predicted_ recurrence dates; _Predicted_ dates show what recurrences will be created in future given that no issue dates will change and assuming that non-closed issues will be closed today; this is to give you overview how your schedule(s) work(s) and in future may be extended to show more than 1 future date at a time

## 1.3 [2019-07-14]

* added 2 new scheduling algorithms:
   * based on last recurrence dates, but recurs only after last recurrence has been closed (i.e. after its close date)
   * based on fixed date configured separately from issue's own start/due dates; recurs only after last recurrence close date; this is the only recurrence scheme that allows multiple in-place recurrence schemes for one issue (and has been introduced exactly to allow that)
* changed input form for recurrence creation:
   * recurrence limit input has been changed from radio buttons to drop-down list; it makes form more compact/consistent
   * wording and order of some options has been changed to create (hopefully) more natural reading experience
   * for readability inactive form inputs now fade out and hide instead of being visible but disabled
 
## 1.2 [2019-07-03]

* plugin is now compatible with Redmine 4.0/Rails 5.2, (2019-07-14: well, actually it is compatible with Redmine 4.0, but due to mistake migrations don't work with Redmine 3.4; either update to v1.3 or copy migration files from there)
* it is now disallowed to create multiple in-place recurrence schedules for single issue. No real world scenario could justify such configuration and it might cause problems for the unwary (2020-01-17: this has actually changed in v1.3 and there is new scheduling algorithm introduced to allow multiple in-place recurrences)

## 1.1 [2019-05-04]

* from now on it is possible to explicitly specify if recurrence will be based on start or due date, for every recurrence type. Previously it was only possible for monthly recurrences. All other recurrences were treated automatically, depending on start/due date availability. You can use this feature to e.g. decide how recurrences based on close date will be treated: you can have either start or due date of next recurrence based on close date of the previous one. Upon upgrading all existing recurrences will be migrated according to previous rules, which were as follows:
   * for monthly recurrences things will be kept unchanged (monthly recurrences already had distinct start/due options)
   * for all of the rest: if start date is available and due date is empty for reference issue - recurrence will be based on start date; otherwise recurrence will be based on due date (that is also true for recurrences based on close date, which may have both start and due dates missing; such recurrence will be based on due date as well)
