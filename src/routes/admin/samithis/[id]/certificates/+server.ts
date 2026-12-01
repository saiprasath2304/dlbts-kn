import { error } from '@sveltejs/kit';
import { requireAdmin } from '#lib/server/guards.ts';
import { isUuid } from '#lib/server/form.ts';
import { registrationCertificates } from '#lib/server/registrations.ts';
import type { RequestHandler } from './$types';

/** ?registration=<id> for one child, or no parameter for every child of the Samithi. */
export const GET: RequestHandler = async ({ locals, url, params }) => {
	requireAdmin(locals);
	if (!isUuid(params.id)) error(404, { message: 'Not found' });
	const id = url.searchParams.get('registration');
	return registrationCertificates(locals, params.id, isUuid(id) ? id : null);
};
