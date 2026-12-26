// Function: a person's walk through the spent and estimated time of recurring
// issues (docs/SPENT-TIME.md): from the menus only, per role, with the irregular
// data of a real installation, deleting and adding schedules without a reload.
// Every link in the panel and on the module tab is followed as well.
// Browser, width and dark mode: see .codex/e2e/lib.mjs.
import fs from 'node:fs';
import { e2e } from '../../.codex/e2e/lib.mjs';
import { rails } from './helpers.mjs';

const ids = JSON.parse(rails(fs.readFileSync('test/e2e/spent_time_walk.rb', 'utf8')).split('\n').pop());

const t = await e2e('spent-time-walk');
const narrow = Number(process.env.RMP_E2E_WIDTH || 1366) < 900;
const expect = (step, ok, seen = '') => { if (!ok) t.problems.push(`${step}${seen === '' ? '' : `: ${seen}`}`); };
const flat = s => (s || '').replace(/\s+/g, ' ').trim();
const text = async sel => {
  const el = t.page.locator(sel).first();
  return (await el.count()) ? flat(await el.textContent()) : '';
};
const same = async (step, sel, wanted) => { const seen = await text(sel); expect(step, seen === wanted, seen || '(nothing)'); };
const count = sel => t.page.locator(sel).count();
const click = async (sel, step) => {
  const el = t.page.locator(sel).first();
  if (!(await el.count())) { t.problems.push(`${step}: nothing to click (${sel})`); return; }
  await el.click();
  await t.settle();
  t.check(step);
  if (await count('#errorExplanation, .flash.error')) t.problems.push(`${step}: ${await text('#errorExplanation, .flash.error')}`);
  if (/^40[34]$|Internal error/.test(await text('#content h2'))) t.problems.push(`${step}: ends in ${await text('#content h2')}`);
};
// The menus: in the page or the side menu of a theme, in the flyout on a narrow screen.
const menu = async (sel, step) => {
  if (narrow) {
    await t.page.click('.mobile-toggle-button');
    await t.page.waitForTimeout(400);
  }
  await click(`:is(#main-menu, #top-menu, #m-sidenav, .flyout-menu) :is(${sel}):visible`, step);
};
const projectPage = async name => {
  await menu('a.projects', 'menu Projects');
  await click(`#projects-index a.project:text-is("${name}"), table.projects a:text-is("${name}")`, `project ${name}`);
};
const issuePage = async (project, id) => {
  await projectPage(project);
  await menu('a.issues', 'menu Issues');
  await click(`#issue-${id} td.subject a`, `issue ${id}`);
};
// Opens every link of a block in a tab of the user's browser; none may end in an error.
const followLinks = async (block, step) => {
  const hrefs = await t.page.locator(`${block} a[href]:not([data-method]):not([data-remote])`)
    .evaluateAll(links => [...new Set(links.map(a => a.href))].filter(h => !h.endsWith('#')));
  const tab = await t.page.context().newPage();
  let link;
  tab.on('pageerror', e => t.problems.push(`${step}: ${link}: ${e.message}`));
  for (const href of hrefs) {
    link = href.replace(t.BASE, '');
    const r = await tab.goto(href, { waitUntil: 'load' });
    if (r.status() >= 400) t.problems.push(`${step}: ${link} answers ${r.status()}`);
    if (await tab.locator('.flash.error, #errorExplanation').count()) t.problems.push(`${step}: ${link} shows an error`);
  }
  await tab.close();
};
// Nothing sticks out of the page; a wide table scrolls in its own box.
const fits = async step => {
  const over = await t.page.evaluate(() => {
    const content = document.querySelector('#issue_recurrences, #project_recurrences_list');
    if (!content) return 0;
    const right = document.documentElement.clientWidth;
    return [...content.querySelectorAll('p, a, h2, .contextual, .query-totals')]
      .filter(e => !e.closest('.autoscroll') && e.getBoundingClientRect().right > right + 1).length;
  });
  expect(`${step}: elements outside the screen`, over === 0, String(over));
};
const panel = '#issue_recurrences p.recurrence-series';
const row = id => `#project_recurrences tr:has(td.issue a[href="/issues/${id}"], a[href="/issues/${id}"])`;
const remove = async id => {
  const done = t.page.waitForResponse(r => r.url().includes(`/recurrences/${id}`), { timeout: 5000 })
    .catch(() => t.problems.push(`delete schedule ${id}: no request`));
  t.page.once('dialog', d => d.accept());
  await click(`#recurrence-${id} a.icon-del`, `delete schedule ${id}`);
  await done;
  await t.page.waitForTimeout(200);
};

// 1. Manager: from the project to a recurrence, its totals, and both lists behind them.
await t.login('manager');
await issuePage('Walk main project', ids.copy);
await same('panel of a recurrence', panel, 'Total (4 issues): Estimated time: 20.00 h, Spent time: 12.50 h');
await fits('panel');
await followLinks('#issue_recurrences', 'panel');
await t.shot('1-panel', 'Manager, from Projects > project > Issues > recurrence: totals of the series, both numbers are links');
await click(`${panel} a >> nth=0`, 'estimated time of the series');
await same('issue list estimated total', 'p.query-totals .total-for-estimated-hours .value', '20.00');
await same('issue list spent total', 'p.query-totals .total-for-spent-hours .value', '12.50');
await t.shot('1-issues-of-the-series', 'Estimated time opens the issues of the series: estimated against spent time per recurrence, same totals');
await t.page.goBack();
await t.settle();
await click(`${panel} a >> nth=1`, 'spent time of the series');
await same('time list total', 'p.query-totals .total-for-hours .value', '12.50');
await t.shot('1-spent-time', 'Spent time opens the time entries of the series: same total');

// 2. Manager: the module tab, its totals and the report.
await projectPage('Walk main project');
await menu('a.issue-recurrences, a[href$="/walk-main/recurrences"]', 'menu Issue recurrences');
await same('tab spent time', `${row(ids.long)} td.spent_hours`, '12.50');
await same('tab estimated time', `${row(ids.long)} td.estimated_hours`, '20.00');
await same('tab total spent', 'p.query-totals .total-for-spent-hours .value', '23.00');
expect('hidden template is not in the list of the manager who may see all', (await count(row(ids.hidden))) === 1);
await fits('module tab');
await followLinks('#project_recurrences_list', 'module tab');
await t.shot('2-module-tab', 'Module tab: totals, estimated and spent time per recurring issue, Report top right with core\'s icon');
await click('#project_recurrences_list .contextual a', 'Report');
expect('report rows', (await count('#time-report tr.last-level')) === 4, String(await count('#time-report tr.last-level')));
await t.shot('2-report', 'Report: hours per recurring issue and month, with core\'s own period filter');

// 3. Deleting on the module tab: the totals move to the other schedule of the issue.
await projectPage('Walk main project');
await menu('a.issue-recurrences, a[href$="/walk-main/recurrences"]', 'menu Issue recurrences');
const scrolled = () => t.page.locator('#project_recurrences_list .autoscroll').evaluate(e => e.scrollLeft);
await t.page.locator(`#recurrence-${ids.first} a.icon-del`).scrollIntoViewIfNeeded();
const right = await scrolled();
await remove(ids.first);
expect('table still scrolled to the delete links', (await scrolled()) > right - 60, `${right} > ${await scrolled()}`);
expect('deleted schedule is gone', (await count(`#recurrence-${ids.first}`)) === 0);
expect('notice after deleting', (await count('#flash_notice')) === 1);
await same('totals on the remaining schedule', `#recurrence-${ids.second} td.spent_hours`, '12.50');
await same('tab total after deleting', 'p.query-totals .total-for-spent-hours .value', '23.00');
await t.shot('3-deleted-first-schedule', 'One of two schedules deleted: the totals now stand with the other one, without a reload');
await remove(ids.second);
expect('issue without schedules is gone', (await count(row(ids.long))) === 0);
await same('tab total without the issue', 'p.query-totals .total-for-spent-hours .value', '10.50');
const live = await text('#project_recurrences_list');
await t.page.reload();
await t.settle();
expect('same list after a reload', live === await text('#project_recurrences_list'));

// 4. Issue page: adding and deleting a schedule changes the totals at once.
await issuePage('Walk main project', ids.plain);
expect('no totals without a series', (await count(panel)) === 0);
await click('#issue_recurrences .contextual a', 'Add');
await t.page.waitForSelector('#new-recurrence form');
await click('#new-recurrence form input[type=submit]', 'submit the schedule');
await t.page.waitForSelector(panel, { timeout: 5000 }).catch(() => t.problems.push('no totals after adding a schedule'));
await same('totals after adding', panel, 'Total (1 issue): Estimated time: 1.00 h, Spent time: 2.00 h');
await t.shot('4-added', 'Issue page: a schedule added, the totals appear without a reload');
const added = await t.page.locator('#recurrences tr[id^=recurrence-]').first().getAttribute('id');
await remove(added.replace('recurrence-', ''));
expect('no totals after deleting', (await count(panel)) === 0);
expect('no schedule after deleting', (await count('#recurrences tr')) === 0);
await t.shot('4-deleted', 'The schedule deleted again: the totals are gone, without a reload');

// 5. Series over two projects: the links leave the project.
await projectPage('Walk main project');
await menu('a.issue-recurrences, a[href$="/walk-main/recurrences"]', 'menu Issue recurrences');
await same('spent time over two projects', `${row(ids.spread)} td.spent_hours`, '4.00');
await click(`${row(ids.spread)} td.estimated_hours a`, 'estimated time over two projects');
await same('issues over two projects', 'p.query-totals .total-for-estimated-hours .value', '6.00');

// 6. All projects: the series of a project where the manager may not view recurrences stays unknown.
await menu('a.projects', 'menu Projects');
await menu('a.issues', 'all issues');
await click('#query_form a.icon-reload', 'clear the filter of before');
if (await count('fieldset#options.collapsed')) await click('fieldset#options legend', 'options');
await t.page.selectOption('#group_by', 'recurrence_of');
await click('#query_form_with_buttons .buttons a.icon-checked, #query_form .buttons a.icon-checked', 'apply');
expect('groups of all issues', (await count('tr.group')) > 1);
expect('series of others in all issues', (await count(`tr.group a[href="/issues/${ids.others}"]`)) === 0);
await t.shot('6-all-issues-grouped', 'All projects, grouped by "Recurrence of": the series of a project where the user may not view recurrences is not shown as one', { full: false });
await menu('a.time-entries', 'all spent time');
await click('#query_form a.icon-reload', 'clear the filter of before');
await t.page.selectOption('#add_filter_select', 'issue.recurrence_of');
await t.settle();
await t.page.selectOption('#operators_issue_recurrence_of', '*');
await click('#query_form_with_buttons .buttons a.icon-checked, #query_form .buttons a.icon-checked', 'apply');
await click('.tabs a:has-text("Report")', 'tab Report');
await t.page.selectOption('#columns', 'year');
await t.settle();
await t.page.selectOption('#criterias', 'recurrence_of');
await t.settle();
t.check('report by Recurrence of');
expect('report has series', (await count('#time-report tr.last-level a')) > 1);
expect('series of others in the report', (await count(`#time-report a[href="/issues/${ids.others}"]`)) === 0);
await t.shot('6-all-time-report', 'All projects, Spent time > Report with criterion "Recurrence of"');

// 7. Closed project: totals, nothing to delete. Without schedules, without estimates.
await menu('a.projects', 'menu Projects');
await projectPage('Walk project without estimates');
await menu('a.issue-recurrences, a[href$="/walk-no-estimate/recurrences"]', 'menu Issue recurrences');
expect('no estimated time', (await count('#project_recurrences td.estimated_hours, .total-for-estimated-hours')) === 0);
await t.shot('7-no-estimates', 'A project whose tracker has no estimated time: no column and no total for it');
await projectPage('Walk project without schedules');
await menu('a.issue-recurrences, a[href$="/walk-empty/recurrences"]', 'menu Issue recurrences');
await same('empty list', '#project_recurrences_list .nodata', 'No data to display');
await t.shot('7-empty', 'A project without schedules');

// 8. Administrator: sees the series of every project.
await t.login('admin');
await issuePage('Walk public project of others', ids.others_copy);
await same('panel as admin', panel, 'Total (3 issues): Estimated time: 6.00 h, Spent time: 4.00 h');

// 9. Member without "View spent time": estimated time only; a template the member may not see is a number.
await t.login('viewer');
await issuePage('Walk main project', ids.hidden_copy);
await same('panel without spent time', panel, 'Total (1 issue): Estimated time: 2.00 h');
expect('hidden template', (await text('#issue_recurrences')).includes(`This is a recurrence of #${ids.hidden}`) &&
  !(await text('#issue_recurrences')).includes('secret'), await text('#issue_recurrences'));
expect('no link to the hidden template', (await count(`#issue_recurrences a[href="/issues/${ids.hidden}"]`)) === 0);
await followLinks('#issue_recurrences', 'panel as viewer');
await t.shot('9-viewer-panel', 'Without "View spent time", template not visible: its number without subject or link, estimated time of the visible issue');
await menu('a.issue-recurrences, a[href$="/walk-main/recurrences"]', 'menu Issue recurrences');
expect('no spent time for the viewer', (await count('td.spent_hours, .total-for-spent-hours, #project_recurrences_list .contextual a')) === 0);
expect('no delete for the viewer', (await count('#project_recurrences_list a.icon-del')) === 0);
await followLinks('#project_recurrences_list', 'module tab as viewer');
await t.shot('9-viewer-module-tab', 'The same member on the module tab: no spent time, no Report, nothing to delete');

// 10. Role limited to own time entries.
await t.login('own');
await issuePage('Walk main project', ids.copy);
await same('own time only', panel, 'Total (4 issues): Estimated time: 20.00 h, Spent time: 0.50 h');
await click(`${panel} a >> nth=1`, 'own spent time');
await same('own time list', 'p.query-totals .total-for-hours .value', '0.50');

// 11. Non-member and member without the permission: nothing of recurrences, no dead links.
await t.login('outsider');
await issuePage('Walk public project of others', ids.others_copy);
expect('no panel for a non-member', (await count('#issue_recurrences')) === 0);
expect('no menu item for a non-member', (await count('#main-menu a[href$="/recurrences"]')) === 0);
await t.shot('11-non-member', 'Non-member on a public project: no recurrences on the issue or in the menu', { full: false });
await t.login('reporter');
await projectPage('E2E project');
await menu('a.time-entries', 'menu Spent time');
expect('no filter without the permission', !(await t.page.locator('#add_filter_select option').allTextContents())
  .some(o => o.includes('Recurrence of')));

// 12. Dutch.
await t.login('dutch');
await issuePage('Walk main project', ids.copy);
await same('panel in Dutch', panel, 'Totaal (4 issues): Geschatte tijd: 20,00 u, Gespendeerde tijd: 12,50 u');
await t.shot('12-dutch-panel', 'The panel in Dutch');
await menu('a.issue-recurrences, a[href$="/walk-main/recurrences"]', 'menu Issue recurrences');
await t.shot('12-dutch-module-tab', 'The module tab in Dutch');

await t.done();
