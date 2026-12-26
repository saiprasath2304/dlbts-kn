import { fail } from '@sveltejs/kit';
import { translate, isLocale } from '#lib/i18n/index.ts';
import { failWith } from '#lib/server/errors.ts';
import { requireAdmin } from '#lib/server/guards.ts';
import { bool, int, str } from '#lib/server/form.ts';
import { createJudgeAccount, setJudgeActive, setJudgePassword } from '#lib/server/accounts.ts';
import { isValidUsername, normalizeUsername, validatePassword } from '#lib/usernames.ts';
import { getSettings, invalidateSettings } from '#lib/server/settings.ts';
import { codeFormatProblem, normalizeCodeFormat } from '#lib/code-format.ts';
import type { Json } from '#lib/database.types.ts';
import type { Actions, PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ locals }) => {
	const [{ data, error }, { data: desk }] = await Promise.all([
		locals.supabase.rpc('code_format_info'),
		locals.supabase
			.from('profiles')
			.select('id, username, display_name, is_active')
			.eq('role', 'frontdesk')
			.order('username')
	]);
	if (error) console.error('settings: code_format_info failed', error.message);
	const info = (data ?? {}) as { locked?: boolean };
	return {
		settings: await getSettings(),
		codeFormat: normalizeCodeFormat(data),
		codeFormatLocked: info.locked === true,
		// Missing until update 11 is run in Supabase.
		codeFormatReady: !error,
		deskAccounts: desk ?? []
	};
};

export const actions: Actions = {
	save: async ({ request, locals }) => {
		const admin = requireAdmin(locals);
		const f = await request.formData();
		const values = {
			app_name: str(f, 'app_name').slice(0, 80),
			event_year: int(f, 'event_year', 0),
			default_locale: str(f, 'default_locale'),
			username_pattern: str(f, 'username_pattern').toLowerCase(),
			password_pattern: str(f, 'password_pattern'),
			autosave_delay_ms: int(f, 'autosave_delay_ms', 800)
		};
		if (
			!values.app_name ||
			values.event_year < 2000 ||
			values.event_year > 2100 ||
			!isLocale(values.default_locale) ||
			!values.username_pattern.includes('{nn}') ||
			!/^[a-z0-9._{}-]+$/.test(values.username_pattern) ||
			!values.password_pattern ||
			values.autosave_delay_ms < 200 ||
			values.autosave_delay_ms > 10000
		) {
			return fail(400, { error: translate(locals.locale, 'error.INVALID_REQUEST') });
		}
		for (const [key, value] of Object.entries(values)) {
			const { error } = await locals.supabase
				.from('app_settings')
				.update({ value, updated_by: admin.id })
				.eq('key', key);
			if (error) return failWith(locals.locale, error);
		}
		invalidateSettings();
		return { success: translate(locals.locale, 'common.saved_ok') };
	},

	codeFormat: async ({ request, locals }) => {
		requireAdmin(locals);
		const f = await request.formData();
		// Checked as typed (no defaults filled in), so a blank box is an error, not a silent reset.
		const format = {
			prefix: str(f, 'prefix').toUpperCase(),
			child: str(f, 'child').toUpperCase(),
			team: str(f, 'team').toUpperCase(),
			digits: int(f, 'digits', 0)
		};
		if (codeFormatProblem(format)) {
			return fail(400, { error: translate(locals.locale, 'error.CODE_FORMAT_INVALID') });
		}
		const { error } = await locals.supabase.rpc('admin_save_code_format', {
			p_format: format as unknown as Json
		});
		if (error) return failWith(locals.locale, error);
		return { success: translate(locals.locale, 'common.saved_ok') };
	},

	deskCreate: async ({ request, locals }) => {
		const admin = requireAdmin(locals);
		const f = await request.formData();
		const t = (k: string, p?: Record<string, string>) => translate(locals.locale, k, p);
		const username = normalizeUsername(str(f, 'username'));
		const password = String(f.get('password') ?? '');
		const displayName = str(f, 'display_name');
		if (!isValidUsername(username)) return fail(400, { error: t('admin.judges.username_help') });
		if (validatePassword(password)) return fail(400, { error: t('admin.judges.password_help') });
		if (!displayName) return fail(400, { error: t('admin.judges.display_name') });
		const created = await createJudgeAccount({
			username,
			password,
			displayName,
			actorId: admin.id,
			role: 'frontdesk'
		});
		if ('error' in created) {
			if (created.error === 'USERNAME_TAKEN')
				return fail(400, { error: t('admin.judges.username_taken') });
			console.error('create front desk login failed:', created.error, created.message);
			return fail(500, { error: t('error.generic') });
		}
		return { success: t('desk.created', { username }) };
	},

	deskPassword: async ({ request, locals }) => {
		const admin = requireAdmin(locals);
		const f = await request.formData();
		const password = String(f.get('password') ?? '');
		if (validatePassword(password))
			return fail(400, { error: translate(locals.locale, 'admin.judges.password_help') });
		const r = await setJudgePassword(str(f, 'id'), password, admin.id);
		if ('error' in r) return fail(400, { error: translate(locals.locale, 'error.generic') });
		return { success: translate(locals.locale, 'common.saved_ok') };
	},

	deskActive: async ({ request, locals }) => {
		const admin = requireAdmin(locals);
		const f = await request.formData();
		const r = await setJudgeActive(str(f, 'id'), bool(f, 'active'), admin.id, null);
		if ('error' in r) return fail(400, { error: translate(locals.locale, 'error.generic') });
		return { success: translate(locals.locale, 'common.saved_ok') };
	},

	reset: async ({ request, locals }) => {
		requireAdmin(locals);
		const f = await request.formData();
		if (str(f, 'confirm') !== 'RESET') {
			return fail(400, { error: translate(locals.locale, 'admin.settings.reset_confirm_label') });
		}
		const { data, error } = await locals.supabase.rpc('admin_reset_event_data', {
			p_confirm: 'RESET'
		});
		if (error) return failWith(locals.locale, error);
		const r = data as { participants: number; marks: number };
		return {
			success: translate(locals.locale, 'admin.settings.reset_done', {
				participants: r.participants,
				marks: r.marks
			})
		};
	}
};
