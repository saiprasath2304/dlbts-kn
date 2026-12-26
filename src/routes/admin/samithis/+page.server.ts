import { fail } from '@sveltejs/kit';
import { translate } from '#lib/i18n/index.ts';
import { failWith } from '#lib/server/errors.ts';
import { bool, isUuid, str } from '#lib/server/form.ts';
import { requireAdmin } from '#lib/server/guards.ts';
import type { Actions, PageServerLoad } from './$types';

/** Every Samithi with its login and how many children it has registered, per group. */
export const load: PageServerLoad = async ({ locals }) => {
	const db = locals.supabase;
	const [{ data: samithis }, { data: regs }, { data: groups }, { data: open }] = await Promise.all([
		db
			.from('samithis')
			.select('id, name, username, email, is_active')
			.order('display_order')
			.order('name'),
		db.from('registrations').select('samithi_id, group_id').limit(10000),
		db.from('groups').select('id, code, name').eq('is_active', true).order('display_order'),
		db.rpc('registration_is_open')
	]);
	const childGroups = (groups ?? []).filter((g) => /\d/.test(g.code));
	const rows = (samithis ?? []).map((s) => {
		const mine = (regs ?? []).filter((r) => r.samithi_id === s.id);
		return {
			...s,
			total: mine.length,
			byGroup: Object.fromEntries(
				childGroups.map((g) => [g.id, mine.filter((r) => r.group_id === g.id).length])
			)
		};
	});
	return { rows, groups: childGroups, registrationOpen: open !== false };
};

export const actions: Actions = {
	add: async ({ request, locals }) => {
		requireAdmin(locals);
		const name = str(await request.formData(), 'name');
		if (!name) return fail(400, { error: translate(locals.locale, 'reg.name') });
		const { data, error } = await locals.supabase.rpc('admin_add_samithi', { p_name: name });
		if (error) return failWith(locals.locale, error);
		const { username } = data as { username: string };
		return {
			success: translate(locals.locale, 'samithis.added', {
				name,
				username,
				password: `pwd-${username}`
			})
		};
	},
	email: async ({ request, locals }) => {
		requireAdmin(locals);
		const f = await request.formData();
		const id = str(f, 'id');
		if (!isUuid(id)) return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
		const { error } = await locals.supabase.rpc('admin_set_samithi_email', {
			p_samithi_id: id,
			p_email: str(f, 'email')
		});
		if (error) return failWith(locals.locale, error);
		return { success: translate(locals.locale, 'samithis.email_saved') };
	},
	registration: async ({ request, locals }) => {
		requireAdmin(locals);
		const open = bool(await request.formData(), 'open');
		const { error } = await locals.supabase.rpc('admin_set_registration_open', { p_open: open });
		if (error) return failWith(locals.locale, error);
		return {
			success: translate(locals.locale, open ? 'samithis.reg_open' : 'samithis.reg_closed')
		};
	}
};
