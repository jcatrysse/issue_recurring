// Function: two schedules on one issue. Each keeps its own last recurrence when
// recurrences or the other schedule are deleted; the list keeps its order; a schedule
// that reopens the issue is refused; an issue that was reopened can be deleted.
import { e2e } from '../../.codex/e2e/lib.mjs';
import { rails, fillRecurrence, projectPage } from './helpers.mjs';

const seed = JSON.parse(rails(`
User.current = User.find_by!(login: 'admin')
Project.where(identifier: 'several').destroy_all
role = Role.find_or_initialize_by(name: 'E2E several')
known = Redmine::AccessControl.permissions.map(&:name)
role.update!(permissions: [:view_issues, :view_issue_description, :edit_issues, :delete_issues, :view_issue_recurrences,
                           :manage_issue_recurrences, :view_time_entries] & known, issues_visibility: 'all')
project = Project.create!(identifier: 'several', name: 'Project several', is_public: false, trackers: Tracker.sorted.to_a,
                          enabled_module_names: %w[issue_tracking issue_recurring time_tracking])
Member.create!(project: project, principal: User.find_by!(login: 'manager'), roles: [role])
today = Date.current
issue, reopened = ['Check with two schedules', 'Check that is reopened'].map do |subject|
  Issue.create!(project: project, tracker: project.trackers.first, author: User.current, subject: subject,
                priority: IssuePriority.active.first, start_date: today - 20, due_date: today - 19, estimated_hours: 1)
end
reopening = IssueRecurrence.create!(issue: reopened.reload, creation_mode: :reopen, anchor_mode: :last_issue_flexible,
                                    mode: :weekly, anchor_to_start: true)
reopening.create(start: today, due: today + 1)
puts
print({issue: issue.id, reopened: reopened.id}.to_json)
`).split('\n').pop());

const t = await e2e('several-schedules');
const p = () => t.page;
const row = id => p().locator(`#recurrence-${id}`);
const shownLast = async id => ((await row(id).innerText()).match(/#(\d+)/) || [])[1];
const schedules = () => p().locator('#recurrences tr[id^=recurrence-]').evaluateAll(rows => rows.map(r => Number(r.id.split('-')[1])));
const expectLast = async (id, issue, when) => {
  const shown = await shownLast(id);
  if (shown !== (issue && String(issue))) t.problems.push(`${when}: last recurrence of schedule ${id} is ${shown}, expected ${issue}`);
};
const openIssue = () => projectPage(t, 'Project several', 'issues', seed.issue);
const deleteIssue = async id => {
  await p().locator('#content > .contextual .drdn-trigger').first().click();
  p().once('dialog', d => d.accept());
  await p().locator('#content > .contextual a.icon-del').first().click();
  await t.settle();
  t.check(`delete issue ${id}`);
  if (rails(`print Issue.exists?(${id})`).endsWith('true')) t.problems.push(`issue ${id} not deleted`);
};
const addSchedule = async (values) => {
  await p().click('#issue_recurrences > .contextual a.icon-add');
  await p().waitForSelector('#recurrence-form');
  await fillRecurrence(p(), values);
  await p().click('#recurrence-form input[type=submit]');
  await p().waitForSelector('#recurrence-form', { state: 'detached' });
  t.check('add schedule');
};

await t.login('manager');
await openIssue();
await addSchedule({ mode: 'weekly' });
await addSchedule({ creation_mode: 'copy_last', mode: 'daily', multiplier: 3, anchor_mode: 'last_issue_fixed' });
const [first, second] = await schedules();
if (!second) t.problems.push('two schedules expected');
await t.shot('added', 'Two schedules on one issue: weekly from the first issue, every 3 days from the last recurrence');

// Reopening the issue would move the dates the copies are based on
const language = code => rails(`User.find_by!(login: 'manager').update_column(:language, '${code}')`);
for (const [code, message] of [['en', /either reopen an issue or copy it/], ['nl', /heropenen of kopiëren, niet allebei/]]) {
  language(code);
  await openIssue();
  await p().click('#issue_recurrences > .contextual a.icon-add');
  await p().waitForSelector('#recurrence-form');
  await fillRecurrence(p(), { creation_mode: 'reopen', anchor_mode: 'last_issue_flexible' });
  await p().locator('#recurrence-preview .nodata', { hasText: message }).waitFor({ timeout: 10000 })
    .catch(() => t.problems.push(`${code}: the preview does not give the reason`));
  await p().click('#recurrence-form input[type=submit]');
  await p().waitForSelector('#recurrence-errors #errorExplanation');
  t.check(`reopening refused (${code})`);
  const text = await p().locator('#recurrence-errors').innerText();
  if (!message.test(text)) t.problems.push(`${code} message: ${text}`);
  if ((await schedules()).length !== 2) t.problems.push(`${code}: schedule that reopens the issue added`);
  await t.shot(`reopen-refused-${code}`, `A schedule that reopens the issue next to those that copy it is refused (${code})`);
}
language('en');

// Recurrences in the order: first, second, second, first
const [a1, b1, b2, a2] = JSON.parse(rails(`
a, b = IssueRecurrence.find(${first}), IssueRecurrence.find(${second})
start = a.issue.start_date
ids = [[a, 7], [b, 3], [b, 6], [a, 14]].map do |schedule, days|
  schedule.create(start: start + days, due: start + days + 1)
  schedule.reload.last_issue_id
end
puts
print ids.to_json`).split('\n').pop());
await openIssue();
await expectLast(first, a2, 'created');
await expectLast(second, b2, 'created');
for (const id of [first, second]) {
  const box = await row(id).locator('a.icon-del').boundingBox();
  if (box.x + box.width > Number(process.env.RMP_E2E_WIDTH || 1366)) t.problems.push(`delete of schedule ${id} is outside the screen`);
}
await t.shot('last-recurrences', 'Each schedule with its own last recurrence');

await row(first).locator(`a[href="/issues/${a2}"]`).click();
await t.settle();
await deleteIssue(a2);
await openIssue();
await expectLast(first, a1, 'after deleting its last recurrence');
await expectLast(second, b2, 'after deleting the last recurrence of the other schedule');
await t.shot('recurrence-deleted', 'Last recurrence of the first schedule deleted: back to its own previous one, not to one of the second');

await row(first).locator('a.icon-edit').click();
await p().waitForSelector('#recurrence-form');
await fillRecurrence(p(), { multiplier: 2 });
await p().click('#recurrence-form input[type=submit]');
await p().waitForSelector('#recurrence-form', { state: 'detached' });
t.check('edit the first schedule');
await openIssue();
if (String(await schedules()) !== String([first, second])) t.problems.push(`order after editing: ${await schedules()}`);
await t.shot('edited', 'First schedule edited: the list keeps its order');

p().once('dialog', d => d.accept());
await row(first).locator('a.icon-del').click();
await row(first).waitFor({ state: 'detached' });
t.check('delete the first schedule');
await expectLast(second, b2, 'after deleting the first schedule');
const totals = await p().locator('.recurrence-series').innerText();
if (!/4 issues/i.test(totals)) t.problems.push(`totals without the recurrences of the deleted schedule: ${totals}`);
await t.shot('schedule-deleted', 'First schedule deleted: its recurrences stay in the totals');

for (const [deleted, previous] of [[b2, b1], [b1, undefined]]) {
  await row(second).locator(`a[href="/issues/${deleted}"]`).click();
  await t.settle();
  await deleteIssue(deleted);
  await openIssue();
  await expectLast(second, previous, `after deleting ${deleted}`);
}
await t.shot('all-deleted', 'All recurrences of the second schedule deleted: it does not take over the one left of the deleted schedule');

await projectPage(t, 'Project several', 'issues', seed.reopened);
await t.shot('reopened', 'An issue that its schedule has reopened');
await deleteIssue(seed.reopened);
await t.shot('reopened-deleted', 'The issue is deleted, with its schedule');

await t.done();
