/**
 * Participant code format, set by the admin under Settings.
 * Same rules as the SQL functions code_format() / render_code_prefix() / admin_save_code_format().
 *
 *   {PREFIX}  e.g. KN (district) or SLBTS (state)
 *   {GROUP}   group number, e.g. 3 for "grp3"
 *   {GENDER}  M or F (empty for teams)
 *   {YEAR}    the event year from Settings
 *   {SEQ}     running number, must be last, e.g. 001
 */
export interface CodeFormat {
	prefix: string;
	child: string;
	team: string;
	digits: number;
}

export const DEFAULT_CODE_FORMAT: CodeFormat = {
	prefix: 'KN',
	child: '{PREFIX}G{GROUP}{GENDER}{YEAR}{SEQ}',
	team: '{PREFIX}T{YEAR}{SEQ}',
	digits: 3
};

export const CODE_TOKENS = ['{PREFIX}', '{GROUP}', '{GENDER}', '{YEAR}', '{SEQ}'] as const;

export function normalizeCodeFormat(raw: unknown): CodeFormat {
	const r = (raw && typeof raw === 'object' ? raw : {}) as Partial<
		Record<keyof CodeFormat, unknown>
	>;
	const str = (v: unknown, d: string) => (typeof v === 'string' && v.trim() ? v.trim() : d);
	const digits = Number(r.digits);
	return {
		prefix: str(r.prefix, DEFAULT_CODE_FORMAT.prefix).toUpperCase(),
		child: str(r.child, DEFAULT_CODE_FORMAT.child),
		team: str(r.team, DEFAULT_CODE_FORMAT.team),
		digits:
			Number.isInteger(digits) && digits >= 2 && digits <= 6 ? digits : DEFAULT_CODE_FORMAT.digits
	};
}

/** A template is valid when it ends with {SEQ} (once) and the rest is tokens or A-Z, 0-9, "-". */
export function templateProblem(template: string): string | null {
	const t = template.trim();
	if (!t.endsWith('{SEQ}') || t.split('{SEQ}').length !== 2) return 'seq';
	let rest = t;
	for (const tok of CODE_TOKENS) rest = rest.split(tok).join('');
	if (!/^[A-Z0-9-]*$/.test(rest)) return 'chars';
	return null;
}

export function codeFormatProblem(f: CodeFormat): string | null {
	if (!/^[A-Z0-9]{1,12}$/.test(f.prefix)) return 'prefix';
	if (!Number.isInteger(f.digits) || f.digits < 2 || f.digits > 6) return 'digits';
	return templateProblem(f.child) ?? templateProblem(f.team);
}

/** Group number from a group code: "grp3" -> "3"; codes without digits are used as-is, upper-cased. */
export function groupToken(groupCode: string) {
	const digits = groupCode.replace(/\D/g, '');
	return digits || groupCode.toUpperCase();
}

/** Example code for the preview, e.g. KNG3M2026001. */
export function exampleCode(
	template: string,
	f: CodeFormat,
	opts: { group?: string; gender?: string; year: number; seq?: number }
) {
	return template
		.split('{PREFIX}')
		.join(f.prefix)
		.split('{GROUP}')
		.join(opts.group ?? '3')
		.split('{GENDER}')
		.join(opts.gender ?? '')
		.split('{YEAR}')
		.join(String(opts.year))
		.split('{SEQ}')
		.join(String(opts.seq ?? 1).padStart(f.digits, '0'));
}
