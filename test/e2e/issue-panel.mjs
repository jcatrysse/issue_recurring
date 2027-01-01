// Function: the "Recurrences" panel on the issue page (hook
// view_issues_show_description_bottom, permission view_issue_recurrences).
import { e2e } from '../../.codex/e2e/lib.mjs';
import { reset, rails } from './helpers.mjs';

const ids = reset();
const t = await e2e('issue-panel');

await t.login('manager');
await t.go(`/issues/${ids.panel}`);
const panel = () => t.page.locator('#issue_recurrences').isVisible();
const inMenu = async () => {
  await t.page.locator('#content > .contextual .drdn-trigger').first().click();
  return t.page.locator('#content > .contextual .add-recurrence').first().isVisible();
};
if (await panel()) t.problems.push('manager: a panel without recurrences');
if (!await inMenu()) t.problems.push('manager: no Add recurrence in the menu');
await t.shot('manager-empty', 'Manager (view + manage): no recurrence yet, so no panel; the "..." menu offers Add recurrence');
await t.page.locator('#content > .contextual .add-recurrence').first().click();
await t.page.waitForSelector('#recurrence-form');
if (!await panel()) t.problems.push('manager: the form is not shown');
if (await t.page.locator('#content .drdn.expanded').count()) t.problems.push('manager: the menu stays open');
if (await t.page.evaluate(() => document.activeElement.id) !== 'recurrence_creation_mode') t.problems.push('manager: the form has no focus');
await t.shot('manager-form', 'The item opens the form in the panel, with the focus on its first field');
await t.page.locator('#recurrence-form a', { hasText: 'Cancel' }).click();
if (await panel()) t.problems.push('manager: the panel stays after Cancel');

await t.login('admin');
await t.go(`/issues/${ids.panel}`);
if (!await inMenu()) t.problems.push('admin: no Add recurrence in the menu');
await t.shot('admin', 'Admin: the "..." menu offers Add recurrence');

await t.login('reporter');
await t.go(`/issues/${ids.panel}`);
if (await t.page.locator('#issue_recurrences').count()) t.problems.push('reporter: panel shown without view_issue_recurrences');
await t.shot('reporter-hidden', 'Reporter (no plugin permission): the issue shows, the panel does not');

await t.login('outsider');
await t.go(`/issues/${ids.private}`, { status: 403 });
await t.shot('outsider-private', 'Outsider: an issue of the private project is refused (403)');

// Module switched off in the project: no panel, even for the manager.
rails("Project.find_by(identifier: 'e2e-private').disable_module!(:issue_recurring)");
await t.login('manager');
await t.go(`/issues/${ids.private}`);
if (await t.page.locator('#issue_recurrences').count()) t.problems.push('module off: panel still shown');
await t.shot('module-off', 'Module "Issue recurring" disabled in the project: no panel for the manager');
rails("Project.find_by(identifier: 'e2e-private').enable_module!(:issue_recurring)");
await t.go(`/issues/${ids.private}`);
if (!(await t.page.locator('#issue_recurrences').count())) t.problems.push('module on: panel missing');
await t.shot('module-on', 'Module enabled again: the panel is back');

await t.done();
