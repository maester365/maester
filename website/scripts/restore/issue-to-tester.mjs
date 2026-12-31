#!/usr/bin/env node
// Turns a restore test report (.github/ISSUE_TEMPLATE/4-restore-test-report.yml) into a credits.testedBy entry in
// each recipe it names (powershell/assets/backup/restore/<service>/<type>/recipe.json). The restore-test-reports
// workflow runs it when someone opens or edits a report (--check) and when a maintainer approves one, then opens a
// pull request.
//
//   ISSUE_BODY=... ISSUE_NUMBER=123 ISSUE_AUTHOR=octocat ISSUE_CREATED=2027-01-12T03:04:05Z node scripts/restore/issue-to-tester.mjs [--check]
//
// The tester is the GitHub account that opened the issue (ISSUE_AUTHOR, from GitHub, not from the body), so nobody can
// credit someone else. The issue body is untrusted: a type must name a recipe that exists, the report must show every
// live eval of that type passing, and nothing from the body is written into a recipe but the Maester version, which
// must look like one. On a problem it prints the reasons, writes them to $RESTORE_ERRORS_FILE when set, and exits 1.
import { appendFileSync, existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const repoRoot = fileURLToPath(new URL('../../..', import.meta.url));
// A GitHub login: 1 to 39 letters, digits and single hyphens, not starting or ending with one.
const loginPattern = { test: (s) => /^[A-Za-z0-9-]{1,39}$/.test(s) && !s.startsWith('-') && !s.endsWith('-') && !s.includes('--') };
const typePattern = /^[a-z0-9-]+\/[a-z0-9-]+$/;
// A Maester version: 3.1.0, or 3.1.0-preview.1.
const versionPattern = {
	test: (v) => {
		const [core, pre] = String(v).split(/-(.*)/s);
		return /^\d+\.\d+\.\d+$/.test(core) && (pre === undefined || /^[A-Za-z0-9.]+$/.test(pre));
	},
};

const fields = new Map([
	['Recipes tested', 'types'],
	['Maester version', 'version'],
	['eval-report.md', 'report'],
	['Before you send it', 'confirm'],
]);

/** The form's answers by field, without GitHub's "_No response_". Only the form's own headings start an answer. */
export function readForm(body) {
	const values = new Map();
	let key;
	let lines = [];
	const finish = () => {
		const value = lines.join('\n').trim();
		if (key && value && value !== '_No response_' && !values.has(key)) values.set(key, value);
	};
	for (const line of String(body ?? '').replace(/\r\n/g, '\n').split('\n')) {
		const label = line.startsWith('### ') ? line.slice(4).trim() : '';
		const next = label ? fields.get(label) : undefined;
		if (!next) {
			lines.push(line);
			continue;
		}
		finish();
		key = next;
		lines = [];
	}
	finish();
	return Object.fromEntries(values);
}

/** The report's results for a type: each eval's id and result, from its table rows (| type | L1 Title | Passed | ... |). */
export function evalsIn(report, type) {
	const results = [];
	const text = String(report ?? '').replace(/^```(?:markdown)?\s*$/gm, '');
	for (const line of text.split('\n')) {
		const cells = line.split(/(?<!\\)\|/).map((c) => c.trim());
		if (cells.length < 5 || cells[1] !== type) continue;
		const id = cells[2].match(/^(L\d)\b/)?.[1];
		results.push({ id: id ?? '', result: cells[3] });
	}
	return results;
}

/** Checks the answers and returns the entry to add to each recipe, or the problems. */
export function toTester(values, { author, created, root = repoRoot } = {}) {
	const errors = [];
	if (!loginPattern.test(String(author ?? ''))) errors.push('The issue was not opened by a GitHub account Maester can credit.');
	const date = String(created ?? '').slice(0, 10);
	if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) errors.push('The date of the issue could not be read.');
	if (!values.confirm || !/- \[[xX]\]/.test(values.confirm)) errors.push('Tick the box to confirm you ran the evals in a test tenant.');
	const version = String(values.version ?? '').trim().replace(/^v/, '');
	if (!versionPattern.test(version)) errors.push('**Maester version** should look like `3.1.0`.');
	const report = String(values.report ?? '');
	if (!/## Maester restore eval report/.test(report)) errors.push('**eval-report.md** should be the whole report, starting with "## Maester restore eval report".');
	if (/against an emulated tenant/i.test(report)) errors.push('The report is from an emulated tenant (Enable-MtGraphFixture), not a live one: run the evals against your test tenant.');
	const types = [...new Set(String(values.types ?? '').split(/[\n,]/).map((t) => t.trim().replace(/^`|`$/g, '')).filter(Boolean))];
	if (types.length === 0) errors.push('Name at least one recipe under **Recipes tested**.');
	if (types.length > 50) errors.push('Name at most 50 recipes in one report.');
	const recipes = [];
	for (const type of types.slice(0, 50)) {
		if (!typePattern.test(type)) {
			errors.push(`\`${type.slice(0, 80)}\` is not a recipe type such as \`entra/group\`.`);
			continue;
		}
		const path = join(root, 'powershell/assets/backup/restore', ...type.split('/'), 'recipe.json');
		// eslint-disable-next-line security/detect-non-literal-fs-filename -- a recipe path built from a checked type
		if (!existsSync(path)) {
			errors.push(`Maester has no restore recipe for \`${type}\`.`);
			continue;
		}
		const results = evalsIn(report, type);
		const ids = [...new Set(results.map((r) => r.id).filter(Boolean))].sort();
		if (results.length === 0) errors.push(`The report has no results for \`${type}\`.`);
		else if (results.some((r) => r.result !== 'Passed' || !r.id)) errors.push(`Not every live eval of \`${type}\` passed in the report.`);
		else recipes.push({ type, path, evals: ids });
	}
	const auth = /AppOnly sign-in/.test(report) ? 'AppOnly' : /Delegated sign-in/.test(report) ? 'Delegated' : undefined;
	const entry = { github: author, date, maester: version, ...(auth ? { auth } : {}) };
	return { errors, recipes, entry };
}

/** The [start, end) of the JSON value after "key": at the top level of the document, or null. */
function valueSpan(text, key) {
	let depth = 0;
	for (let i = 0; i < text.length; i++) {
		const ch = text.charAt(i);
		if (ch === '"') {
			let j = i + 1;
			while (j < text.length && text.charAt(j) !== '"') j += text.charAt(j) === '\\' ? 2 : 1;
			const name = text.slice(i + 1, j);
			i = j;
			if (depth === 1 && name === key) {
				let k = j + 1;
				while (/\s/.test(text.charAt(k))) k++;
				if (text.charAt(k) !== ':') continue;
				k++;
				while (/\s/.test(text.charAt(k))) k++;
				const start = k;
				let d = 0;
				for (; k < text.length; k++) {
					const c = text.charAt(k);
					if (c === '"') {
						k++;
						while (k < text.length && text.charAt(k) !== '"') k += text.charAt(k) === '\\' ? 2 : 1;
					} else if (c === '{' || c === '[') d++;
					else if (c === '}' || c === ']') {
						d--;
						if (d === 0) return [start, k + 1];
					}
				}
				return null;
			}
		} else if (ch === '{' || ch === '[') depth++;
		else if (ch === '}' || ch === ']') depth--;
	}
	return null;
}

/**
 * The recipe's text with the tester added to credits.testedBy, keeping the rest of the file as it is. A tester who
 * already has an entry has it replaced by the newer one.
 */
export function addTester(text, entry, evals) {
	const recipe = JSON.parse(text);
	if (!recipe.credits?.author) throw new Error(`${recipe.type} has no credits.author.`);
	const credits = { ...recipe.credits };
	const tested = (credits.testedBy ?? []).filter((t) => String(t?.github).toLowerCase() !== entry.github.toLowerCase());
	tested.push({ ...entry, evals });
	credits.testedBy = tested;
	const span = valueSpan(text, 'credits');
	if (!span) throw new Error(`${recipe.type}: credits could not be found in the file.`);
	const compact = JSON.stringify(credits).replace(/^\{/, '{ ').replace(/\}$/, ' }').replace(/":/g, '": ').replace(/,"/g, ', "');
	const updated = text.slice(0, span[0]) + compact + text.slice(span[1]);
	JSON.parse(updated);
	return updated;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
	const { errors, recipes, entry } = toTester(readForm(process.env.ISSUE_BODY), {
		author: process.env.ISSUE_AUTHOR,
		created: process.env.ISSUE_CREATED,
	});
	if (errors.length) {
		const message = errors.map((e) => `- ${e}`).join('\n');
		console.error(message);
		if (process.env.RESTORE_ERRORS_FILE) writeFileSync(process.env.RESTORE_ERRORS_FILE, `${message}\n`);
		process.exit(1);
	}
	if (process.argv.includes('--check')) {
		console.log(JSON.stringify({ entry, recipes: recipes.map((r) => ({ type: r.type, evals: r.evals })) }, null, 2));
	} else {
		for (const recipe of recipes) {
			// eslint-disable-next-line security/detect-non-literal-fs-filename -- a recipe path built from a checked type
			writeFileSync(recipe.path, addTester(readFileSync(recipe.path, 'utf8'), entry, recipe.evals));
			console.log(`Credited @${entry.github} as a tester of ${recipe.type}.`);
		}
		if (process.env.GITHUB_OUTPUT) {
			appendFileSync(process.env.GITHUB_OUTPUT, `types=${recipes.map((r) => r.type).join(', ')}\ntester=${entry.github}\n`);
		}
	}
}
