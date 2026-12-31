import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { addTester, evalsIn, readForm, toTester } from './issue-to-tester.mjs';

const report = (rows) =>
	[
		'## Maester restore eval report',
		'',
		'- Maester 3.1.0, PowerShell 7.5.4, AppOnly sign-in',
		'',
		'| Type | Eval | Result | Detail |',
		'| --- | --- | --- | --- |',
		...rows,
	].join('\n');

const body = (overrides = {}) => {
	const answers = {
		'Recipes tested': 'entra/group',
		'Maester version': '3.1.0',
		'eval-report.md': '```markdown\n' + report(['| entra/group | L1 Round trip, update | Passed | |', '| entra/group | L3 Idempotent after an update | Passed | |']) + '\n```',
		'Before you send it': '- [X] I ran the evals in a test tenant',
		...overrides,
	};
	return Object.entries(answers).map(([k, v]) => `### ${k}\n\n${v}`).join('\n\n');
};

const who = { author: 'octocat', created: '2027-01-12T03:04:05Z' };

test('a report in which every eval passed credits the issue author on each recipe', () => {
	const { errors, recipes, entry } = toTester(readForm(body()), who);
	assert.deepEqual(errors, []);
	assert.deepEqual(entry, { github: 'octocat', date: '2027-01-12', maester: '3.1.0', auth: 'AppOnly' });
	assert.equal(recipes.length, 1);
	assert.deepEqual(recipes[0].evals, ['L1', 'L3']);
});

test('a failed eval, a missing recipe or an emulated run is refused', () => {
	const failed = toTester(readForm(body({ 'eval-report.md': report(['| entra/group | L1 Round trip, update | Failed | 400 |']) })), who);
	assert.match(failed.errors.join(' '), /Not every live eval/);
	const missing = toTester(readForm(body({ 'Recipes tested': 'entra/not-a-type' })), who);
	assert.match(missing.errors.join(' '), /no restore recipe/);
	const badType = toTester(readForm(body({ 'Recipes tested': '../../etc/passwd' })), who);
	assert.match(badType.errors.join(' '), /is not a recipe type/);
	const emulated = toTester(readForm(body({ 'eval-report.md': report(['| entra/group | L1 Round trip, update | Passed | |']) + '\n- **Against an emulated tenant (Enable-MtGraphFixture)**' })), who);
	assert.match(emulated.errors.join(' '), /emulated tenant/);
	const unticked = toTester(readForm(body({ 'Before you send it': '- [ ] I ran the evals' })), who);
	assert.match(unticked.errors.join(' '), /Tick the box/);
	const noAuthor = toTester(readForm(body()), { author: 'bad login!', created: who.created });
	assert.match(noAuthor.errors.join(' '), /GitHub account/);
	const version = toTester(readForm(body({ 'Maester version': '3.1; rm -rf' })), who);
	assert.match(version.errors.join(' '), /Maester version/);
});

test('reads the eval rows of one type only', () => {
	const text = report(['| entra/group | L1 Round trip, update | Passed | |', '| entra/other | L1 Round trip, update | Failed | |']);
	assert.deepEqual(evalsIn(text, 'entra/group'), [{ id: 'L1', result: 'Passed' }]);
});

test('adds the tester to credits.testedBy and keeps the rest of the recipe as it was', () => {
	const path = fileURLToPath(new URL('../../../powershell/assets/backup/restore/entra/group/recipe.json', import.meta.url));
	const original = readFileSync(path, 'utf8');
	const updated = addTester(original, { github: 'octocat', date: '2027-01-12', maester: '3.1.0' }, ['L1', 'L3']);
	const recipe = JSON.parse(updated);
	assert.equal(recipe.credits.author, JSON.parse(original).credits.author);
	assert.deepEqual(recipe.credits.testedBy.at(-1), { github: 'octocat', date: '2027-01-12', maester: '3.1.0', evals: ['L1', 'L3'] });
	// Only the credits line changes.
	const before = original.split('\n');
	const after = updated.split('\n');
	assert.equal(after.length, before.length);
	assert.equal(after.filter((line, i) => line !== before[i]).length, 1);
	// A second report from the same tester replaces their entry.
	const again = JSON.parse(addTester(updated, { github: 'OctoCat', date: '2027-02-01', maester: '3.2.0' }, ['L1']));
	assert.equal(again.credits.testedBy.filter((t) => t.github.toLowerCase() === 'octocat').length, 1);
	assert.equal(again.credits.testedBy.at(-1).date, '2027-02-01');
});
