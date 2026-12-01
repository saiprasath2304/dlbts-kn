import { requireSamithi } from '#lib/server/guards.ts';
import { isUuid } from '#lib/server/form.ts';
import { registrationCertificates } from '#lib/server/registrations.ts';
import type { RequestHandler } from './$types';

/** ?registration=<id> for one child, or no parameter for every child of the Samithi. */
export const GET: RequestHandler = async ({ locals, url }) => {
	requireSamithi(locals);
	const id = url.searchParams.get('registration');
	return registrationCertificates(locals, null, isUuid(id) ? id : null);
};
