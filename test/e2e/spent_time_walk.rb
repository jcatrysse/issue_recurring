# frozen_string_literal: true

# Data for spent-time-walk.mjs, made again on every run: projects walk-*, with a
# series of two schedules, a hidden template, a tracker no longer used, series over
# two projects, a closed and an archived project, and one role without members.
User.current = admin = User.find_by!(login: 'admin')
manager = User.find_by!(login: 'manager')
today = Date.current
Setting.timespan_format = 'decimal'
old = Project.where("identifier LIKE 'walk-%'")
IssueRecurrence.where(issue_id: Issue.where(project_id: old.select(:id)).select(:id)).delete_all
old.each(&:destroy)

user = lambda do |login, language = 'en'|
  u = User.find_by(login: login) || User.new(firstname: login.capitalize, lastname: 'Walk', mail: login + '@example.net')
  u.login = login
  u.password = u.password_confirmation = 'Redmine7Test!'
  u.language = language
  u.status = User::STATUS_ACTIVE
  u.must_change_passwd = false
  u.save!(validate: false)
  u
end
viewer, own, dutch, locked = user.call('viewer'), user.call('own'), user.call('dutch', 'nl'), user.call('locked')

full = Role.find_by!(name: 'E2E full')
full.update!(time_entries_visibility: 'all')
full.add_permission!(:view_time_entries)
role = lambda do |name, permissions, **attrs|
  r = Role.find_or_initialize_by(name: name)
  known = Redmine::AccessControl.permissions.map(&:name)
  r.permissions = (permissions + [:view_issue_description]) & known
  r.update!({issues_visibility: 'default', time_entries_visibility: 'all'}.merge(attrs))
  r
end
view = [:view_issues, :view_issue_recurrences]
viewers = role.call('Walk viewer', view)
owners = role.call('Walk own time', view + [:view_time_entries, :log_time], time_entries_visibility: 'own')
role.call('Walk without members', view + [:view_time_entries])
# redmine_view_issue_description, when installed, opens issues to its permission only
if Redmine::AccessControl.permission(:view_issue_description)
  Role.non_member.add_permission!(:view_issue_description)
end

trackers = Tracker.sorted.to_a
project = lambda do |identifier, name, modules, **attrs|
  Project.create!({identifier: identifier, name: name, is_public: false, trackers: trackers,
                   enabled_module_names: modules}.merge(attrs))
end
all = %w[issue_tracking time_tracking issue_recurring]
main = project.call('walk-main', 'Walk main project', all)
other = project.call('walk-other', 'Walk public project of others', all, is_public: true)
moved = project.call('walk-moved', 'Walk project without the module', all - ['issue_recurring'])
closed = project.call('walk-closed', 'Walk closed project', all)
archived = project.call('walk-archived', 'Walk archived project', all)
empty = project.call('walk-empty', 'Walk project without schedules', all)
no_estimate = project.call('walk-no-estimate', 'Walk project without estimates', all)
[main, moved, closed, archived, empty, no_estimate].each do |p|
  Member.create!(project: p, principal: manager, roles: [full])
end
{viewer => viewers, own => owners, dutch => full, locked => full}.each do |u, r|
  Member.create!(project: main, principal: u, roles: [r])
end

issue = lambda do |p, subject, **attrs|
  Issue.create!({project: p, tracker: trackers.first, author: manager, subject: subject,
                 priority: IssuePriority.default || IssuePriority.first}.merge(attrs)).reload
end
schedule = lambda do |template, copies, **attrs|
  User.current = admin
  r = IssueRecurrence.new({creation_mode: :copy_first, anchor_mode: :first_issue_fixed, anchor_to_start: true,
                           mode: :monthly_day_from_first, multiplier: 1, include_subtasks: true}.merge(attrs))
  r.issue = template.reload
  r.save!
  copies.times { r.create(r.advance(start: template.start_date, due: template.due_date)); r.reload }
  r
end
log = lambda do |target, hours, days_ago, by = manager|
  te = TimeEntry.new(project: target.project, issue: target, hours: hours,
                     spent_on: today - days_ago, activity: TimeEntryActivity.shared.first)
  te.user = te.author = by
  te.save!(validate: false)
end
series = lambda do |p, subject, copies, **attrs|
  t = issue.call(p, subject, start_date: today - 95, due_date: today - 94, estimated_hours: 2, **attrs)
  schedule.call(t, copies)
  log.call(t, 1.0, 90)
  t.recurrence_copies.order(:id).each_with_index { |c, i| log.call(c, 1.5, 60 - 30 * i) }
  t
end

long = issue.call(main, 'Walk: monthly inspection of the survey equipment on board, with a subject that is long enough to need more than one line in a list on a narrow screen',
                  start_date: today - 95, due_date: today - 90, estimated_hours: 4)
issue.call(main, 'Walk: prepare the checklist', parent_issue_id: long.id, start_date: today - 95, due_date: today - 90,
           estimated_hours: 1)
first = schedule.call(long, 3)
second = schedule.call(long, 0, mode: :yearly)
copies = long.recurrence_copies.where(parent_id: nil).order(:id).to_a
log.call(long, 3, 92)
log.call(copies[0], 5, 62)
log.call(copies[0].children.first, 0.5, 63, own)
log.call(copies[1], 4, 31, locked)
locked.lock!
short = series.call(main, 'Walk: weekly report', 2)
hidden = series.call(main, 'Walk: secret template', 1)
hidden.reload.update_columns(is_private: true, author_id: admin.id)
plain = issue.call(main, 'Walk: an ordinary issue', start_date: today, due_date: today, estimated_hours: 1)
log.call(plain, 2, 5)
gone = trackers.last
dropped = issue.call(main, 'Walk: tracker no longer used here', tracker: gone, start_date: today - 40, due_date: today - 40)
schedule.call(dropped, 1)
main.reload.trackers = trackers - [gone]

spread = series.call(main, 'Walk: moves to another project', 2)
spread.recurrence_copies.order(:id).last.reload.update!(project: moved)
others = series.call(other, 'Walk: series of others', 2)
series.call(closed, 'Walk: series in a closed project', 2)
closed.reload.close
series.call(archived, 'Walk: series in an archived project', 1)
archived.reload.archive
bare = Tracker.find_by(name: 'Walk bare') || Tracker.new(name: 'Walk bare', default_status: IssueStatus.sorted.first)
bare.core_fields = Tracker::CORE_FIELDS - ['estimated_hours']
bare.save!
no_estimate.trackers = [bare]
t = issue.call(no_estimate, 'Walk: series without estimates', tracker: bare, start_date: today - 40, due_date: today - 40)
schedule.call(t, 1)
log.call(t, 1, 39)

puts({long: long.id, copy: copies[0].id, first: first.id, second: second.id, short: short.id,
      hidden: hidden.id, hidden_copy: hidden.recurrence_copies.first.id, plain: plain.id,
      spread: spread.id, others: others.id, others_copy: others.recurrence_copies.first.id}.to_json)
