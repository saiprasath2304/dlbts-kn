import { loadSamithiResults, samithiResultActions } from '#lib/server/samithi-results.ts';
import type { Actions, PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ locals }) => loadSamithiResults(locals);

export const actions: Actions = {
	send: (e) => samithiResultActions.send(e),
	sendAll: (e) => samithiResultActions.sendAll(e)
};
