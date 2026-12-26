import { requireFrontdesk } from '#lib/server/guards.ts';
import { certificateDeskActions, loadCertificateDesk } from '#lib/server/certificate-desk.ts';
import type { Actions, PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ locals }) => loadCertificateDesk(locals);

export const actions: Actions = {
	resend: (e) => {
		requireFrontdesk(e.locals);
		return certificateDeskActions.resend(e);
	},
	sendPending: (e) => {
		requireFrontdesk(e.locals);
		return certificateDeskActions.sendPending(e);
	},
	retryFailed: (e) => {
		requireFrontdesk(e.locals);
		return certificateDeskActions.retryFailed(e);
	}
};
