import { loadCertificateSetup } from '#lib/server/certificate.ts';
import type { PageServerLoad } from './$types';

/** Every registered child with their Samithi and attendance; certificates only for Present. */
export const load: PageServerLoad = async ({ locals }) => {
	const db = locals.supabase;
	const [{ data: regs }, { data: samithis }, setup] = await Promise.all([
		db
			.from('registrations')
			.select('id, name, samithi_id, participant_id')
			.order('name')
			.limit(5000),
		db.from('samithis').select('id, name').order('display_order').order('name'),
		loadCertificateSetup(locals, false)
	]);
	const pids = (regs ?? []).map((r) => r.participant_id).filter((id): id is string => !!id);
	const people = new Map<string, { code: string; attendance: string | null }>();
	for (let i = 0; i < pids.length; i += 500) {
		const { data } = await db
			.from('participants')
			.select('id, code, attendance')
			.in('id', pids.slice(i, i + 500));
		for (const p of data ?? []) people.set(p.id, { code: p.code, attendance: p.attendance });
	}
	const samithiName = new Map((samithis ?? []).map((s) => [s.id, s.name]));
	return {
		ready: setup.ready,
		samithis: samithis ?? [],
		children: (regs ?? []).map((r) => {
			const p = r.participant_id ? people.get(r.participant_id) : undefined;
			return {
				id: r.id,
				name: r.name,
				samithiId: r.samithi_id,
				samithi: samithiName.get(r.samithi_id) ?? '',
				code: p?.code ?? '',
				present: p?.attendance === 'present'
			};
		})
	};
};
