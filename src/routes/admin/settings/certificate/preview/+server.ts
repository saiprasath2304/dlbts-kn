import { requireAdmin } from '#lib/server/guards.ts';
import { str } from '#lib/server/form.ts';
import { loadCertificateSetup, pdfResponse, renderCertificates } from '#lib/server/certificate.ts';
import { groupNumber, normalizeConfig } from '#lib/certificate.ts';
import type { RequestHandler } from './$types';

/** A one-page sample PDF using the layout on screen (saved or not). */
export const POST: RequestHandler = async ({ request, locals }) => {
	requireAdmin(locals);
	const f = await request.formData();
	const setup = await loadCertificateSetup(locals);
	let config = setup.config;
	try {
		config = normalizeConfig(JSON.parse(str(f, 'config')));
	} catch {
		// fall back to the saved layout
	}
	const pdf = await renderCertificates(
		[
			{
				name: str(f, 'name') || 'Sample Name',
				gender: str(f, 'gender') === 'F' ? 'F' : 'M',
				group: groupNumber(str(f, 'group')),
				event: str(f, 'event') || 'Sample Event'
			}
		],
		{ config, assets: setup.assets }
	);
	return pdfResponse(pdf, 'certificate-sample.pdf', true);
};
