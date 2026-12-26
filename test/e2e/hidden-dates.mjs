// Function: dates of recurrences follow the start and due date hidden from a role by
// redmine_issue_field_visibility; without that plugin all dates are shown.
import { e2e } from '../../.codex/e2e/lib.mjs';
import { rails, fillRecurrence, projectPage } from './helpers.mjs';

const setup = JSON.parse(rails(`
User.current = User.find_by!(login: 'admin')
Project.where(identifier: 'hidden-dates').each { |old| old.destroy }
project = Project.create!(identifier: 'hidden-dates', name: 'Project hidden dates', is_public: false,
                          trackers: Tracker.sorted.to_a, enabled_module_names: %w[issue_tracking issue_recurring])
role = Role.find_or_initialize_by(name: 'E2E hidden dates')
role.update!(permissions: Role.find_by!(name: 'E2E full').permissions, issues_visibility: 'all')
Member.create!(project: project, principal: User.find_by!(login: 'manager'), roles: [role])
start = Date.current.next_month.beginning_of_month + 9
issue = Issue.create!(project: project, tracker: project.trackers.first, author: User.current, subject: 'Monthly check',
                      priority: IssuePriority.active.first, start_date: start, due_date: start + 2)
IssueRecurrence.create!(issue: issue, mode: :monthly_day_from_first, anchor_mode: :first_issue_fixed,
                        anchor_to_start: true, lead_days: 3)
puts
print({issue: issue.id, role: role.id, format: Setting.date_format,
       plugin: Redmine::Plugin.installed?(:redmine_issue_field_visibility)}.to_json)
`).split('\n').pop());

const hide = fields => setup.plugin && rails(`
s = Setting.plugin_redmine_issue_field_visibility.to_h
hidden = (s['hiddenfields'] || {}).merge('${setup.role}' => ${JSON.stringify(fields)}.to_h { |f| [f, '1'] })
Setting.plugin_redmine_issue_field_visibility = s.merge('hiddenfields' => hidden)`);

const t = await e2e('hidden-dates');
const p = () => t.page;
const date = /\d{1,4}[-\/.]\d\d[-\/.]\d{2,4}/g;
const dates = async sel => ((await p().locator(sel).first().innerText()).match(date) || []).length;
const expect = async (step, sel, wanted) => {
  const seen = await dates(sel);
  if (seen !== wanted) t.problems.push(`${step}: ${seen} date(s), expected ${wanted}`);
};

const cases = setup.plugin
  ? [['none', [], 3, 3], ['start', ['start_date'], 1, 1], ['due', ['due_date'], 2, 2], ['both', ['start_date', 'due_date'], 0, 0]]
  : [['none', [], 3, 3]];
for (const [name, fields, shown, columns] of cases) {
  hide(fields);
  await t.login('manager');
  await projectPage(t, 'Project hidden dates', 'issues', setup.issue);
  await expect(`${name}: panel`, '#issue_recurrences', shown);
  await t.shot(`${name}-panel`, `Hidden: ${name}. Recurrences on the issue page`);

  await p().click('#issue_recurrences tr[id^=recurrence-] a.icon-edit');
  await p().waitForSelector('#recurrence-form');
  await fillRecurrence(p(), { multiplier: 2 });
  await p().waitForTimeout(1200);
  await t.settle();
  t.check(`${name}: preview`);
  const cells = await p().locator('#recurrence-preview tbody tr:first-child td').count();
  if (cells !== columns) t.problems.push(`${name}: preview with ${cells} column(s), expected ${columns}`);
  await t.shot(`${name}-form`, `Hidden: ${name}. The form with its preview`);

  await projectPage(t, 'Project hidden dates', 'recurrences');
  await expect(`${name}: tab`, '#project_recurrences', shown);
  const created = await p().locator('#project_recurrences th', { hasText: 'Created on' }).count();
  if (created !== (fields.includes('start_date') ? 0 : 1)) t.problems.push(`${name}: ${created} column(s) "Created on"`);
  await t.shot(`${name}-tab`, `Hidden: ${name}. The list of recurrences`);
}
hide([]);
await t.done();
