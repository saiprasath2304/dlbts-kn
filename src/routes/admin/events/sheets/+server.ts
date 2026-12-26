import { isUuid } from '#lib/server/form.ts';
import { requireAdmin } from '#lib/server/guards.ts';
import { markingSheetsPdf } from '#lib/server/marking-sheets.ts';
import type { RequestHandler } from './$types';

/** One merged PDF: a marking sheet per judge per event. ?event=<id> for one event only. */
export const GET: RequestHandler = async ({ locals, url }) => {
	requireAdmin(locals);
	const event = url.searchParams.get('event');
	const pdf = await markingSheetsPdf(locals, locals.locale, isUuid(event) ? event : undefined);
	const stamp = new Date().toISOString().slice(0, 10);
	return new Response(new Uint8Array(pdf), {
		headers: {
			'content-type': 'application/pdf',
			'content-disposition': `attachment; filename="marking-sheets-${stamp}.pdf"`,
			'cache-control': 'no-store'
		}
	});
};
