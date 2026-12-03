import { json } from '@sveltejs/kit';
import type { RequestHandler } from './$types';

/**
 * Polled by the scoring page: whether the organisers have opened marking and,
 * with ?event=, the current attendance of that event's participants.
 */
export const GET: RequestHandler = async ({ locals, url }) => {
	const eventId = url.searchParams.get('event') ?? '';
	const [{ data: open }, entries] = await Promise.all([
		locals.supabase.rpc('scoring_is_open'),
		/^[0-9a-f-]{36}$/i.test(eventId)
			? locals.supabase
					.from('event_participants')
					.select('participants(id, attendance)')
					.eq('event_id', eventId)
					.eq('is_active', true)
			: null
	]);
	const attendance = Object.fromEntries(
		(entries?.data ?? [])
			.filter((e) => e.participants)
			.map((e) => [e.participants!.id, e.participants!.attendance])
	);
	return json(
		{ scoringOpen: open === true, attendance },
		{ headers: { 'cache-control': 'no-store' } }
	);
};
