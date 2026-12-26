import { error } from '@sveltejs/kit';
import { requireFrontdesk } from '#lib/server/guards.ts';
import { isUuid } from '#lib/server/form.ts';
import { registrationCertificates } from '#lib/server/registrations.ts';
import type { RequestHandler } from './$types';

/** ?samithi=<id>&registration=<id> for one child, or only ?samithi=<id> for the whole Samithi. */
export const GET: RequestHandler = async ({ locals, url }) => {
	requireFrontdesk(locals);
	const samithi = url.searchParams.get('samithi');
	const registration = url.searchParams.get('registration');
	if (!isUuid(samithi)) error(404, { message: 'Not found' });
	return registrationCertificates(locals, samithi, isUuid(registration) ? registration : null);
};
