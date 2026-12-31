// Reads who wrote, tested, fixed and reported each Maester Backup restore recipe, from the `credits` block of
// powershell/assets/backup/restore/<service>/<type>/recipe.json, for the contributors page (scripts/contributors.mjs).
// Each piece of work carries the product it helped (the recipe's service), so a card can show "Intune: 4 recipes".
//
// Credit is declared in the recipe, like a test's Author and Contributor, rather than read from git: a tester's result
// is often committed by a maintainer, and the person who ran the live evals would be lost.
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { backupProduct } from '../src/lib/backup-products.mjs';

const repoRoot = fileURLToPath(new URL('../..', import.meta.url));
// A GitHub login: 1 to 39 letters, digits and single hyphens, not starting or ending with one.
const loginPattern = { test: (s) => /^[A-Za-z0-9-]{1,39}$/.test(s) && !s.startsWith('-') && !s.endsWith('-') && !s.includes('--') };
const datePattern = /^\d{4}-\d{2}-\d{2}$/;

/** The points one piece of restore work adds to a contributor's rank. Testing scores high on purpose. */
export const RESTORE_WEIGHTS = { author: 5, tester: 3, fixer: 3, contributor: 2, reporter: 1 };

function jsonFiles(folder, name) {
	// eslint-disable-next-line security/detect-non-literal-fs-filename -- a folder of this repository
	if (!existsSync(folder)) return [];
	const found = [];
	// eslint-disable-next-line security/detect-non-literal-fs-filename -- a folder of this repository
	for (const entry of readdirSync(folder, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
		const path = join(folder, entry.name);
		if (entry.isDirectory()) found.push(...jsonFiles(path, name));
		else if (entry.isFile() && (name ? entry.name === name : entry.name.endsWith('.json'))) found.push(path);
	}
	return found;
}

function readJson(path, root) {
	try {
		// eslint-disable-next-line security/detect-non-literal-fs-filename -- a file of this repository
		return JSON.parse(readFileSync(path, 'utf8'));
	} catch (error) {
		throw new Error(`${relative(root, path)}: ${error.message}`);
	}
}

/**
 * Returns every piece of restore work, one per person and recipe and role:
 * { github, type, name, product, role: author|contributor|tester|fixer|reporter, date?, issue? }.
 * Throws when a credit names something that is not a GitHub login, so a typo fails the build instead of making a
 * profile no one owns.
 */
export function readRestoreCredits(root = repoRoot) {
	const names = new Map();
	for (const path of jsonFiles(join(root, 'powershell/assets/backup/catalogue'))) {
		const entry = readJson(path, root);
		if (entry?.type) names.set(entry.type, entry.displayName ?? entry.type);
	}
	const work = [];
	const problems = [];
	for (const path of jsonFiles(join(root, 'powershell/assets/backup/restore'), 'recipe.json')) {
		const recipe = readJson(path, root);
		const credits = recipe?.credits;
		if (!recipe?.type || !credits) continue;
		const where = relative(root, path).replaceAll('\\', '/');
		const product = backupProduct(String(recipe.type).split('/')[0]);
		const base = { type: recipe.type, name: names.get(recipe.type) ?? recipe.type, product: product.key };
		const add = (github, role, extra = {}) => {
			if (!loginPattern.test(String(github ?? ''))) {
				problems.push(`${where}: credits ${role} '${github}' is not a GitHub login.`);
				return;
			}
			work.push({ github, ...base, role, ...extra });
		};
		add(credits.author, 'author');
		for (const login of credits.contributors ?? []) add(login, 'contributor');
		for (const test of credits.testedBy ?? []) {
			if (!datePattern.test(String(test?.date ?? ''))) problems.push(`${where}: credits.testedBy for ${test?.github} has no date (yyyy-MM-dd).`);
			else add(test?.github, 'tester', { date: test.date });
		}
		for (const fix of credits.fixedBy ?? []) add(fix?.github, 'fixer', fix?.issue ? { issue: Number(fix.issue) } : {});
		for (const report of credits.reportedBy ?? []) add(report?.github, 'reporter', report?.issue ? { issue: Number(report.issue) } : {});
	}
	if (problems.length) throw new Error(`The restore recipes' credits are not valid:\n  ${problems.join('\n  ')}`);
	return work;
}
