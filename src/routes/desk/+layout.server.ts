import { requireFrontdesk } from '#lib/server/guards.ts';
import type { LayoutServerLoad } from './$types';

/** Front desk: attendance and certificates only. The database enforces the same limits. */
export const load: LayoutServerLoad = async ({ locals }) => {
	requireFrontdesk(locals);
	return {};
};
