import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, readdirSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';

test('retired native tests redirect to their surviving checks without removing URL-contract entries', async () => {
	const previous = process.cwd();
	// redirects.mjs reads ../powershell/assets/Maester.LegacyIds.json from the website root, so the fixture is a
	// website folder beside a powershell folder.
	const root = mkdtempSync(join(tmpdir(), 'maester-redirects-'));
	const fixture = join(root, 'website');
	const source = new URL('../../src/lib/redirects.mjs', import.meta.url);
	const registry = new URL('../../../build/golden/native-test-replacements/', import.meta.url);
	const replacements = Object.fromEntries(
		readdirSync(registry)
			.filter((name) => name.endsWith('.txt'))
			.map((name) => [name.slice(0, -4), readFileSync(new URL(name, registry), 'utf8').trim()])
	);
	const contract = readFileSync(new URL('../../src/data/url-contract.txt', import.meta.url), 'utf8');
	try {
		mkdirSync(join(fixture, 'src/data'), { recursive: true });
		mkdirSync(join(root, 'powershell/assets'), { recursive: true });
		writeFileSync(
			join(root, 'powershell/assets/Maester.LegacyIds.json'),
			readFileSync(new URL('../../../powershell/assets/Maester.LegacyIds.json', import.meta.url))
		);
		mkdirSync(join(fixture, 'blog'), { recursive: true });
		mkdirSync(join(fixture, 'dist/docs/tests'), { recursive: true });
		writeFileSync(join(fixture, 'src/data/test-catalog.json'), JSON.stringify({ Tests: [], TestReplacements: replacements }));
		writeFileSync(join(fixture, 'src/data/versions.json'), JSON.stringify({ commands: {} }));
		writeFileSync(join(fixture, 'src/data/url-contract.txt'), contract);
		writeFileSync(join(fixture, 'blog/authors.yml'), '');
		writeFileSync(join(fixture, 'dist/docs/tests.html'), 'catalog');
		for (const replacement of new Set(Object.values(replacements))) {
			if (replacement === 'retired') continue;
			writeFileSync(join(fixture, `dist/docs/tests/${replacement}.html`), 'survivor');
		}
		process.chdir(fixture);
		const { buildRedirects } = await import(source.href + '?retired-test-fixture');
		const rules = buildRedirects(join(fixture, 'dist'));
		assert.ok(rules.includes('/docs/tests/AD-GPOREP-16 /docs/tests/AD-GPOREP-15 301'));
		assert.ok(rules.includes('/docs/tests/AD-GPOS-01 /docs/tests/AD-GPO-01 301'));
		assert.ok(rules.includes('/docs/next/* /docs/:splat 301'));
		const redirects = new Map(rules.map((line) => line.split(/\s+/).slice(0, 2)));
		let verified = 0;
		for (const path of contract.split('\n').map((line) => line.trim())) {
			const id = path.match(/^\/docs\/(?:next\/)?tests\/([^/]+)$/)?.[1];
			if (!replacements[id]) continue;
			const current = path.replace(/^\/docs\/next\//, '/docs/');
			// A test retired with no replacement goes to the catalog.
			const target = replacements[id] === 'retired' ? '/docs/tests' : `/docs/tests/${replacements[id]}`;
			assert.equal(redirects.get(current), target, path);
			// A retired test's preview URL has its own rule; check it too.
			if (replacements[id] === 'retired') assert.equal(redirects.get(path), target, path);
			verified++;
		}
		assert.ok(verified >= 36, 'real contract must exercise the retired AD test URLs in both URL trees');
		assert.equal(readFileSync(join(fixture, 'src/data/url-contract.txt'), 'utf8'), contract);
	} finally {
		process.chdir(previous);
		rmSync(root, { recursive: true, force: true });
	}
});
