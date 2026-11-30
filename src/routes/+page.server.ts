import { redirect } from '@sveltejs/kit';
import { homeFor } from '#lib/server/guards.ts';
import type { PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ locals }) => {
	if (!locals.profile) redirect(303, '/login');
	redirect(303, homeFor(locals.profile.role));
};
