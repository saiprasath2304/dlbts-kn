import { error } from '@sveltejs/kit';
import { isUuid } from '#lib/server/form.ts';
import { requireAdmin } from '#lib/server/guards.ts';
import { buildSamithiPdfs } from '#lib/server/samithi-results.ts';
import type { RequestHandler } from './$types';

/** ?samithi=<id>&file=results|feedback – one Samithi's results (finalized events only) or feedback. */
export const GET: RequestHandler = async ({ locals, url }) => {
	requireAdmin(locals);
	const id = url.searchParams.get('samithi');
	if (!isUuid(id)) error(400, { message: 'Choose a Samithi' });
	const { data: s } = await locals.supabase
		.from('samithis')
		.select('name')
		.eq('id', id)
		.maybeSingle();
	if (!s) error(404, { message: 'Not found' });
	const files = await buildSamithiPdfs(locals, s.name, locals.locale);
	const file = url.searchParams.get('file') === 'feedback' ? files[1] : files[0];
	if (!file) error(404, { message: 'No feedback yet' });
	return new Response(new Uint8Array(file.content), {
		headers: {
			'content-type': 'application/pdf',
			'content-disposition': `attachment; filename="${file.filename}"`,
			'cache-control': 'no-store'
		}
	});
};
