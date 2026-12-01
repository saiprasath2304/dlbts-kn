import { fail } from '@sveltejs/kit';
import { translate } from '#lib/i18n/index.ts';
import { failWith } from '#lib/server/errors.ts';
import { str } from '#lib/server/form.ts';
import { requireAdmin } from '#lib/server/guards.ts';
import { loadGroupsWithEvents } from '#lib/server/admin.ts';
import { loadCertificateSetup } from '#lib/server/certificate.ts';
import { normalizeConfig } from '#lib/certificate.ts';
import type { Json } from '#lib/database.types.ts';
import type { Actions, PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ locals }) => {
	const [setup, groups] = await Promise.all([
		loadCertificateSetup(locals),
		loadGroupsWithEvents(locals.supabase)
	]);
	return {
		setup,
		// Event names repeat across groups (e.g. Drawing), so options are keyed by id.
		events: groups.flatMap((g) =>
			g.events.map((e) => ({
				id: e.id,
				code: e.code,
				name: e.name,
				group: g.name,
				groupCode: g.code
			}))
		)
	};
};

const KEYS = new Set(['template', 'sign_dp', 'sign_dec']);
const DATA_URL = /^data:(image\/(?:png|jpeg));base64,([A-Za-z0-9+/=]+)$/;

export const actions: Actions = {
	save: async ({ request, locals }) => {
		requireAdmin(locals);
		let config;
		try {
			config = normalizeConfig(JSON.parse(str(await request.formData(), 'config')));
		} catch {
			return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
		}
		const { error } = await locals.supabase.rpc('admin_save_certificate_config', {
			p_config: config as unknown as Json
		});
		if (error) return failWith(locals.locale, error);
		return { success: translate(locals.locale, 'cert.saved') };
	},
	/** Images arrive already resized by the browser, as a data URL. Empty data removes the image. */
	asset: async ({ request, locals }) => {
		requireAdmin(locals);
		const f = await request.formData();
		const key = str(f, 'key');
		const data = str(f, 'data');
		if (!KEYS.has(key))
			return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
		const m = data ? DATA_URL.exec(data) : null;
		if (data && (!m || m[2].length > 4_000_000))
			return fail(400, { error: translate(locals.locale, 'cert.image_too_big') });
		const { error } = await locals.supabase.rpc('admin_save_certificate_asset', {
			p_key: key,
			p_mime: m?.[1] ?? 'image/png',
			p_data: m?.[2] ?? null
		});
		if (error) return failWith(locals.locale, error);
		return { success: translate(locals.locale, m ? 'cert.image_saved' : 'cert.image_removed') };
	}
};
