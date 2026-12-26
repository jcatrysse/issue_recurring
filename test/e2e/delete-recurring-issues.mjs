// Function: deleting the last recurrence of a schedule by a user who may delete issues
// but not manage recurrences, and deleting a project with recurrences.
import { e2e } from '../../.codex/e2e/lib.mjs';
import { rails, projectPage } from './helpers.mjs';

const ids = JSON.parse(rails(`
User.current = User.find_by!(login: 'admin')
Project.where(identifier: ['tidy', 'tidy-other']).each(&:destroy)
role = Role.find_or_initialize_by(name: 'E2E tidy')
known = Redmine::AccessControl.permissions.map(&:name)
role.update!(permissions: [:view_issues, :view_issue_description, :delete_issues, :view_issue_recurrences] & known,
             issues_visibility: 'default')
project, other = %w[tidy tidy-other].map do |id|
  Project.create!(identifier: id, name: 'Project ' + id, is_public: false, trackers: Tracker.sorted.to_a,
                  enabled_module_names: %w[issue_tracking issue_recurring])
end
Member.create!(project: project, principal: User.find_by!(login: 'reporter'), roles: [role])
today = Date.current
issue = Issue.create!(project: project, tracker: project.trackers.first, author: User.current, subject: 'Weekly check',
                      priority: IssuePriority.active.first, start_date: today - 14, due_date: today - 12)
Issue.create!(project: project, tracker: project.trackers.first, author: User.current, subject: 'Weekly subtask',
              priority: IssuePriority.active.first, parent_issue_id: issue.id, start_date: today - 14, due_date: today - 12)
IssueRecurrence.create!(issue: issue.reload, mode: :weekly, anchor_mode: :first_issue_fixed, anchor_to_start: true,
                        include_subtasks: true)
IssueRecurrence.renew_all(true)
copies = issue.recurrence_copies.where(parent_id: nil).order(:id).to_a
# the first recurrence of a schedule is deleted from another project
moved = Issue.create!(project: project, tracker: project.trackers.first, author: User.current, subject: 'Moved check',
                      priority: IssuePriority.active.first, start_date: today - 7, due_date: today - 6)
IssueRecurrence.create!(issue: moved, mode: :weekly, anchor_mode: :first_issue_fixed, anchor_to_start: true)
IssueRecurrence.renew_all(true)
moved.reload.recurrence_copies.last.update_columns(project_id: other.id)
puts
print({issue: issue.id, moved: moved.id, copies: copies.map(&:id)}.to_json)
`).split('\n').pop());

const t = await e2e('delete-recurring-issues');
const p = () => t.page;
const last = id => rails(`print IssueRecurrence.find_by(issue_id: ${id}).last_issue_id.inspect`).split('\n').pop();
const count = sel => p().locator(sel).count();
const accept = () => p().once('dialog', d => d.accept());
if (ids.copies.length < 2) t.problems.push(`seed: ${ids.copies.length} recurrence(s)`);
const [previous, latest] = ids.copies.slice(-2);

await t.login('reporter');
await projectPage(t, 'Project tidy', 'issues', ids.issue);
if (await count('#issue_recurrences a.icon-del')) t.problems.push('delete offered without the permission');
if (!(await count(`#issue_recurrences a[href="/issues/${latest}"]`))) t.problems.push('last recurrence not shown');
await t.shot('schedule', 'User who may delete issues, not manage recurrences: the schedule with its last recurrence');
await p().click(`#issue_recurrences a[href="/issues/${latest}"]`);
await t.settle();
await p().locator('#content > .contextual .drdn-trigger').first().click();
accept();
await p().locator('#content > .contextual a.icon-del').first().click();
await t.settle();
t.check('delete the last recurrence');
if (!(await count('#flash_notice'))) t.problems.push('no notice after deleting the issue');
await projectPage(t, 'Project tidy', 'issues', ids.issue);
if (!(await count(`#issue_recurrences a[href="/issues/${previous}"]`))) t.problems.push('previous recurrence not shown as the last');
if (last(ids.issue) !== String(previous)) t.problems.push(`last issue ${last(ids.issue)}, expected ${previous}`);
await t.shot('issue-deleted', 'The last recurrence deleted: the schedule goes on from the one before');

await t.login('admin');
for (const identifier of ['tidy-other', 'tidy']) {
  await t.go('/admin/projects');
  await p().locator(`tr:has(a[href*="/projects/${identifier}/settings"], a[href$="/projects/${identifier}"]) td.buttons a`).first().click();
  await p().locator('#context-menu a.icon-del').click();
  await t.settle();
  await p().fill('#confirm', identifier);
  await p().locator('#content form input[type=submit]').click();
  await t.settle();
  t.check(`delete ${identifier}`);
  // the job deletes the project after the answer
  for (let i = 0; i < 6 && rails(`print Project.exists?(identifier: '${identifier}')`).endsWith('true'); i++) await p().waitForTimeout(1000);
  if (rails(`print Project.exists?(identifier: '${identifier}')`).endsWith('true')) t.problems.push(`project ${identifier} still exists`);
  if (identifier === 'tidy-other' && last(ids.moved) !== 'nil') t.problems.push(`last issue of the other schedule: ${last(ids.moved)}`);
}
if (!rails(`print IssueRecurrence.where(issue_id: [${ids.issue}, ${ids.moved}]).count`).endsWith('0')) t.problems.push('schedules left behind');
await t.go('/admin/projects');
if (await count('a[href*="/projects/tidy"]')) t.problems.push('project still in the list');
await t.shot('projects-deleted', 'Administrator: both projects with recurrences are gone');

await t.done();
