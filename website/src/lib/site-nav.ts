// The site's main menu: the top bar on every page (components/SiteHeaderBar.astro) and, on phones, the docs drawer
// (components/overrides/Sidebar.astro), where Starlight's own menu button replaces the top bar's.
export const siteNav = [
	{ label: 'Docs', href: '/docs/intro' },
	{ label: 'Test catalog', href: '/docs/tests' },
	{ label: 'Backup catalog', href: '/docs/backup/restore-coverage' },
	{ label: 'Blog', href: '/blog' },
	{ label: 'Contributors', href: '/contributors' },
	{ label: 'Pricing', href: '/pricing' },
	{ label: 'Manifesto', href: 'https://maester.cloud/manifesto' },
	{ label: 'Packs', href: 'https://packs.maester.cloud' },
	{ label: 'Maester Cloud ↗', href: 'https://maester.cloud' },
];

/** A page's path without the `.html` the build adds (build.format 'file') or a trailing slash. */
export const pagePath = (pathname: string) => pathname.replace(/(index)?\.html$/, '').replace(/(.)\/$/, '$1') || '/';

// Whether a path is the item's page or below it, segment by segment, so /blog does not claim /blogger.
const under = (path: string, base: string) => path === base || path.startsWith(`${base}/`);

// The backup catalog's own pages: what can be restored and the catalogue of types.
const backupCatalog = ['/docs/backup/restore-coverage', '/docs/backup/catalogue'];

/** Whether a menu item is the page's own: every docs page belongs to Docs, except the two catalogs' own pages. */
export const isCurrentNav = (pathname: string, href: string) => {
	const path = pagePath(pathname);
	const inBackupCatalog = backupCatalog.some((base) => under(path, base));
	if (href === '/docs/tests') return under(path, '/docs/tests');
	if (href === '/docs/backup/restore-coverage') return inBackupCatalog;
	if (href === '/docs/intro') return under(path, '/docs') && !under(path, '/docs/tests') && !inBackupCatalog;
	return href.startsWith('/') && under(path, href);
};
