import { error, fail } from '@sveltejs/kit';
import { groupNumber } from '#lib/certificate.ts';
import { loadCertificateSetup, pdfResponse, renderCertificates } from './certificate.ts';
import { translate } from '#lib/i18n/index.ts';
import { failWith } from './errors.ts';
import { isUuid, optStr, str } from './form.ts';
import type { FormData as RegFormData, Registration } from '#lib/registration.ts';

/** Form options and the Samithi's registrations (admins pass the Samithi id). */
export async function loadRegistrations(
	locals: App.Locals,
	samithiId: string | null,
	withCertificates = false
) {
	const db = locals.supabase;
	const [form, list, cert] = await Promise.all([
		db.rpc('samithi_form_data', { p_samithi_id: samithiId }),
		db.rpc('samithi_registrations', { p_samithi_id: samithiId }),
		withCertificates ? loadCertificateSetup(locals, false) : null
	]);
	if (form.error) throw form.error;
	return {
		form: form.data as unknown as RegFormData,
		registrations: (list.data ?? []) as unknown as Registration[],
		certificatesReady: cert?.ready ?? false
	};
}

const PRIZE = /^(first|second|third)$/;
const prize = (f: globalThis.FormData, k: string) => {
	const v = str(f, k);
	return PRIZE.test(v) ? v : null;
};

/** Form actions shared by the Samithi page and the admin's Samithi page. */
export const registrationActions = {
	save: async ({ request, locals }: { request: Request; locals: App.Locals }) => {
		const f = await request.formData();
		const id = str(f, 'id');
		const samithiId = str(f, 'samithi_id');
		const data = {
			name: str(f, 'name'),
			group_id: str(f, 'group_id'),
			gender: str(f, 'gender'),
			dob: str(f, 'dob'),
			doj: str(f, 'doj'),
			email: str(f, 'email').toLowerCase(),
			group2_exam: str(f, 'group2_exam') === 'yes',
			event1_id: optStr(f, 'event1_id'),
			event1_prize: prize(f, 'event1_prize'),
			event2_id: optStr(f, 'event2_id'),
			event2_prize: prize(f, 'event2_prize'),
			team_event_id: optStr(f, 'team_event_id'),
			team_prize: prize(f, 'team_prize'),
			group_event_id: optStr(f, 'group_event_id'),
			group_event_prize: prize(f, 'group_event_prize')
		};
		const { data: saved, error } = await locals.supabase.rpc('save_registration', {
			p_id: isUuid(id) ? id : null,
			p_samithi_id: isUuid(samithiId) ? samithiId : null,
			p_data: data
		});
		if (error) return failWith(locals.locale, error);
		const { code } = saved as { code: string };
		return {
			success: translate(locals.locale, 'reg.saved', { name: data.name, code }),
			code,
			name: data.name
		};
	},
	delete: async ({ request, locals }: { request: Request; locals: App.Locals }) => {
		const f = await request.formData();
		const id = str(f, 'id');
		if (!isUuid(id)) return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
		const { error } = await locals.supabase.rpc('delete_registration', { p_id: id });
		if (error) return failWith(locals.locale, error);
		return { success: translate(locals.locale, 'reg.deleted') };
	}
};

/**
 * PDF certificates for one registration, or for all of a Samithi's registrations:
 * one page per child per event.
 */
export async function registrationCertificates(
	locals: App.Locals,
	samithiId: string | null,
	registrationId: string | null
) {
	const built = await buildCertificatePdf(locals, samithiId, registrationId);
	if (built === 'not_ready') error(409, { message: translate(locals.locale, 'cert.not_ready') });
	if (built === 'none_present')
		error(404, { message: translate(locals.locale, 'cert.none_present') });
	if (built === 'no_events') error(404, { message: 'Not found' });
	return pdfResponse(built.pdf, built.filename);
}

/**
 * The certificate PDF for one child (registrationId) or a whole Samithi.
 * Only children marked Present get one. Also used to email certificates.
 */
export async function buildCertificatePdf(
	locals: App.Locals,
	samithiId: string | null,
	registrationId: string | null,
	setupIn?: Awaited<ReturnType<typeof loadCertificateSetup>>
): Promise<{ pdf: Buffer; filename: string } | 'not_ready' | 'none_present' | 'no_events'> {
	const [{ form, registrations }, setup] = await Promise.all([
		loadRegistrations(locals, samithiId),
		setupIn ?? loadCertificateSetup(locals)
	]);
	if (!setup.ready) return 'not_ready';
	// Only children marked present on the attendance page get a certificate.
	const chosen = (
		registrationId
			? registrations.filter((r) => r.id === registrationId)
			: [...registrations].sort((a, b) => a.name.localeCompare(b.name))
	).filter((r) => r.attendance === 'present');
	if (chosen.length === 0) return 'none_present';
	const people = chosen.flatMap((r) => {
		const group = groupNumber(form.groups.find((g) => g.id === r.group_id)?.code);
		return [r.event1, r.event2, r.team_event, r.group_event]
			.filter((e): e is string => !!e)
			.map((event) => ({ name: r.name, gender: r.gender, group, event }));
	});
	if (people.length === 0) return 'no_events';
	const pdf = await renderCertificates(people, setup);
	const slug = registrationId
		? `${chosen[0].code ?? chosen[0].name}`
		: `${form.samithi?.name ?? 'samithi'}-all`;
	return { pdf, filename: `certificate-${slug}.pdf` };
}
