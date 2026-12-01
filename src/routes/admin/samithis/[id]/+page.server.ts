import { error } from '@sveltejs/kit';
import { isUuid } from '#lib/server/form.ts';
import { requireAdmin } from '#lib/server/guards.ts';
import { loadRegistrations, registrationActions } from '#lib/server/registrations.ts';
import type { Actions, PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ locals, params }) => {
	if (!isUuid(params.id)) error(404, { message: 'Not found' });
	const { data: samithi } = await locals.supabase
		.from('samithis')
		.select('id, name, username')
		.eq('id', params.id)
		.maybeSingle();
	if (!samithi) error(404, { message: 'Not found' });
	return { samithi, ...(await loadRegistrations(locals, samithi.id, true)) };
};

export const actions: Actions = {
	save: (e) => {
		requireAdmin(e.locals);
		return registrationActions.save(e);
	},
	delete: (e) => {
		requireAdmin(e.locals);
		return registrationActions.delete(e);
	}
};
