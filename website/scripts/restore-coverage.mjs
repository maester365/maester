// Writes src/data/restore-coverage.json, the data of the restore coverage page (docs/backup/restore-coverage.mdx):
// every type in the Maester Backup catalogue (powershell/assets/backup/catalogue) and every sub-object it reads for
// each object (its `children`), with whether Maester ships a restore recipe for it
// (powershell/assets/backup/restore/<service>/<type>/recipe.json).
//
// prepare-data.mjs runs it before every `npm run dev` and `npm run build`, so the page always matches the catalogue
// and the recipes of the commit the site is built from: adding a recipe or a catalogue type changes the page with
// no other edit. The file is not kept in git.
//
// It fails, and so does the build, when a recipe names a type the catalogue does not have, or a sub-object (children
// or collections) the type's catalogue entry does not read: the page would otherwise claim a restore for something Maester never backs up.
//
//   node scripts/restore-coverage.mjs [--out <path>]
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { BACKUP_PRODUCTS as PRODUCTS, spellOut } from '../src/lib/backup-products.mjs';

const repoRoot = fileURLToPath(new URL('../..', import.meta.url));

// roleAssignments -> Role assignments, members -> Members
const humanise = (property) => {
	const words = property.replace(/([a-z0-9])([A-Z])/g, '$1 $2').toLowerCase();
	return words[0].toUpperCase() + words.slice(1);
};

/** A catalogue value that is a list or a comma-separated string, as an array. */
function listOf(value) {
	if (value === undefined || value === null || value === '') return [];
	return Array.isArray(value) ? value : String(value).split(',');
}

/** The JSON files under a folder, recursively, in a stable order. */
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

const readJson = (path) => {
	try {
		// eslint-disable-next-line security/detect-non-literal-fs-filename -- a file of this repository
		return JSON.parse(readFileSync(path, 'utf8'));
	} catch (error) {
		throw new Error(`${relative(repoRoot, path)}: ${error.message}`);
	}
};

// A GitHub login: letters, digits and single hyphens, at most 39 characters (the engine checks the same).
// A GitHub login: 1 to 39 letters, digits and single hyphens, not starting or ending with one.
const loginPattern = { test: (s) => /^[A-Za-z0-9-]{1,39}$/.test(s) && !s.startsWith('-') && !s.endsWith('-') && !s.includes('--') };

/** The credits a coverage row shows: the author and the last live test, or null when the recipe has none. */
export function recipeCredits(recipe) {
	const credits = recipe?.credits;
	if (!credits || !loginPattern.test(String(credits.author ?? ''))) return null;
	const tests = (credits.testedBy ?? []).filter((t) => loginPattern.test(String(t?.github ?? '')) && /^\d{4}-\d{2}-\d{2}$/.test(String(t?.date ?? '')));
	const last = tests.toSorted((a, b) => a.date.localeCompare(b.date)).at(-1);
	return {
		author: credits.author,
		lastTested: last ? { github: last.github, date: last.date } : null,
		testers: [...new Set(tests.map((t) => t.github))],
	};
}

/**
 * Builds the coverage data from a repository checkout. Throws when a recipe names a type or a sub-object the
 * catalogue does not have.
 */
export function buildRestoreCoverage(root = repoRoot) {
	const catalogueRoot = join(root, 'powershell/assets/backup/catalogue');
	const recipeRoot = join(root, 'powershell/assets/backup/restore');

	const entries = jsonFiles(catalogueRoot).map(readJson);
	if (entries.length === 0) throw new Error(`No catalogue entries in ${relative(root, catalogueRoot)}.`);

	const recipes = new Map();
	for (const path of jsonFiles(recipeRoot, 'recipe.json')) {
		const recipe = readJson(path);
		if (!recipe.type) throw new Error(`${relative(root, path)} has no type.`);
		recipes.set(recipe.type, { recipe, path: relative(root, path).replaceAll('\\', '/') });
	}

	const types = new Set(entries.map((e) => e.type));
	const problems = [];
	for (const [type, { path, recipe }] of recipes) {
		if (!types.has(type)) {
			problems.push(`${path} restores ${type}, which is not in the backup catalogue.`);
			continue;
		}
		const entry = entries.find((e) => e.type === type);
		const read = new Set((entry.children ?? []).map((c) => c.property));
		for (const child of recipe.children ?? []) {
			if (child?.property && !read.has(child.property)) {
				problems.push(`${path} restores ${type}'s ${child.property}, which its catalogue entry does not read.`);
			}
		}
		// A collection can also be a list in the object itself: read with $expand, or as one of its properties when the
		// entry reads them all (no $select) or selects it.
		const expanded = new Set(listOf(entry.source?.expand).map((e) => String(e).split('(')[0].trim()));
		const selected = listOf(entry.source?.select).map((e) => String(e).trim());
		for (const collection of recipe.collections ?? []) {
			const property = collection?.property;
			if (!property || read.has(property) || expanded.has(property)) continue;
			if (selected.length === 0 || selected.includes(property)) continue;
			problems.push(`${path} restores ${type}'s ${property}, which its catalogue entry does not read.`);
		}
	}
	if (problems.length) throw new Error(`The restore recipes do not match the backup catalogue:\n  ${problems.join('\n  ')}`);

	const known = new Map(PRODUCTS.map((p, i) => [p.key, { ...p, order: i }]));
	const services = [...new Set(entries.map((e) => e.service))];
	const products = services
		.map((key) => known.get(key) ?? { key, name: spellOut(key), initials: key.slice(0, 2).toUpperCase(), order: PRODUCTS.length })
		.sort((a, b) => a.order - b.order || a.name.localeCompare(b.name))
		.map(({ order, ...p }) => p);

	const rows = [];
	for (const product of products) {
		const ofProduct = entries
			.filter((e) => e.service === product.key)
			.sort((a, b) => a.displayName.localeCompare(b.displayName, 'en', { sensitivity: 'base' }) || a.type.localeCompare(b.type));
		for (const entry of ofProduct) {
			const found = recipes.get(entry.type);
			// A sub-object is restored by the recipe when it is written one by one (children), as one whole list
			// (collections, such as Intune assignments sent to {id}/assign), or inside the object's own body: a recipe
			// whose update is a PUT (updateMethod) replaces the whole object, its sub-objects included, such as a
			// settings catalog policy's settings.
			const recipeChildren = new Set(
				[...(found?.recipe.children ?? []), ...(found?.recipe.collections ?? [])].map((c) => c?.property).filter(Boolean),
			);
			const inBody = found?.recipe.updateMethod?.toUpperCase?.() === 'PUT';
			rows.push({
				product: product.key,
				type: entry.type,
				name: entry.displayName,
				tier: entry.tier,
				source: entry.source?.kind ?? null,
				backedUp: entry.enabled === true,
				recipe: Boolean(found),
				operations: found ? (found.recipe.singleton ? ['update'] : (found.recipe.operations ?? [])) : [],
				recipePath: found?.path ?? null,
				// An AI agent restores from the backed-up object, so only a type Backup-MtTenant reads can be.
				ai: entry.enabled === true,
				// Who wrote the recipe and who last tested it live (its credits): the page shows them, and a recipe no one
				// has tested live is marked as needing a tester.
				credits: found ? recipeCredits(found.recipe) : null,
			});
			for (const child of [...(entry.children ?? [])].sort((a, b) => a.property.localeCompare(b.property))) {
				rows.push({
					product: product.key,
					type: entry.type,
					parent: entry.displayName,
					property: child.property,
					name: humanise(child.property),
					tier: entry.tier,
					source: entry.source?.kind ?? null,
					backedUp: entry.enabled === true,
					recipe: Boolean(found) && (recipeChildren.has(child.property) || inBody),
					operations: [],
					recipePath: found && (recipeChildren.has(child.property) || inBody) ? found.path : null,
					// An AI agent restores from the backed-up object, so only a type Backup-MtTenant reads can be.
					ai: entry.enabled === true,
				});
			}
		}
	}

	const count = (list) => ({
		types: list.filter((r) => !r.property).length,
		subObjects: list.filter((r) => r.property).length,
		recipes: list.filter((r) => r.recipe).length,
		backedUp: list.filter((r) => r.backedUp).length,
		ai: list.filter((r) => r.ai).length,
		tested: list.filter((r) => !r.property && r.credits?.lastTested).length,
	});
	for (const product of products) product.counts = count(rows.filter((r) => r.product === product.key));

	return { totals: count(rows), products, rows };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
	const at = process.argv.indexOf('--out');
	const out = at > 0 ? process.argv[at + 1] : fileURLToPath(new URL('../src/data/restore-coverage.json', import.meta.url));
	try {
		const coverage = buildRestoreCoverage();
		// eslint-disable-next-line security/detect-non-literal-fs-filename -- the output path: src/data or one given with --out
		mkdirSync(dirname(out), { recursive: true });
		// eslint-disable-next-line security/detect-non-literal-fs-filename -- the output path: src/data or one given with --out
		writeFileSync(out, `${JSON.stringify(coverage, null, '\t')}\n`);
		const t = coverage.totals;
		console.log(`restore-coverage: ${t.types} types and ${t.subObjects} sub-objects in ${coverage.products.length} products; ${t.recipes} with a restore recipe.`);
	} catch (error) {
		console.error(`restore-coverage: ${error.message}`);
		process.exit(1);
	}
}
