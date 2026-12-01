import { requireSamithi } from '#lib/server/guards.ts';
import { loadRegistrations, registrationActions } from '#lib/server/registrations.ts';
import type { Actions, PageServerLoad } from './$types';

/** The only screen a Samithi login sees: add children and the list of those added. */
export const load: PageServerLoad = async ({ locals }) => {
	requireSamithi(locals);
	return loadRegistrations(locals, null, true);
};

export const actions: Actions = {
	save: (e) => {
		requireSamithi(e.locals);
		return registrationActions.save(e);
	},
	delete: (e) => {
		requireSamithi(e.locals);
		return registrationActions.delete(e);
	}
};
