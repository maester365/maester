// The products of Maester Backup, in the order maester.dev shows them, with the name and icon the rest of the site
// uses for the same product (src/lib/report-icons.mjs; public/report-icons/v1). The restore coverage page
// (scripts/restore-coverage.mjs) groups its tabs by them, and the contributors page shows each person's restore work
// by them (scripts/restore-credits.mjs). A catalogue service not listed here is shown after these, with its key
// spelled out and its initials.
export const BACKUP_PRODUCTS = [
	{ key: 'entra', name: 'Entra ID', icon: '/report-icons/v1/products/entra.svg' },
	{ key: 'intune', name: 'Intune', icon: '/report-icons/v1/products/intune.svg' },
	{ key: 'exchange', name: 'Exchange Online', icon: '/report-icons/v1/products/exchange.png' },
	{ key: 'purview', name: 'Purview', icon: '/report-icons/v1/products/purview.svg' },
	{ key: 'teams', name: 'Teams', icon: '/report-icons/v1/products/teams.svg' },
	{ key: 'sharepoint', name: 'SharePoint', icon: '/report-icons/v1/products/sharepoint.svg' },
	{ key: 'defender', name: 'Defender', icon: '/report-icons/v1/products/defender.svg' },
	{ key: 'global-secure-access', name: 'Global Secure Access', icon: '/report-icons/v1/features/entra-global-secure-access.svg' },
	{ key: 'copilot', name: 'Copilot', icon: '/report-icons/v1/products/copilot-studio.svg' },
	{ key: 'graph', name: 'Microsoft 365', icon: '/report-icons/v1/products/microsoft-365.svg' },
	{ key: 'azure', name: 'Azure', icon: '/report-icons/v1/products/azure.svg' },
	{ key: 'fabric', name: 'Fabric', icon: '/report-icons/v1/products/fabric.svg' },
	{ key: 'power-platform', name: 'Power Platform', initials: 'PP' },
	{ key: 'azure-devops', name: 'Azure DevOps', icon: '/report-icons/v1/products/azure-devops.svg' },
];

export const spellOut = (key) => key.split('-').filter(Boolean).map((w) => w[0].toUpperCase() + w.slice(1)).join(' ');

/** The product of a catalogue service key, with its position in BACKUP_PRODUCTS as `order`. */
export function backupProduct(key) {
	const index = BACKUP_PRODUCTS.findIndex((p) => p.key === key);
	if (index >= 0) return { ...BACKUP_PRODUCTS[index], order: index };
	return { key, name: spellOut(key), initials: key.slice(0, 2).toUpperCase(), order: BACKUP_PRODUCTS.length };
}
