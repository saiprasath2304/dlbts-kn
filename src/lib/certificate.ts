/**
 * Certificate layout, shared by the admin editor (HTML preview) and the PDF.
 * Positions are fractions of the template's width (x) and height (y), so the
 * layout fits any image size. Sizes are fractions of the template width.
 */
export type FieldKind = 'text' | 'tick' | 'image';
export type FieldKey =
	| 'name'
	| 'event'
	| 'held_on'
	| 'tick_selvi'
	| 'tick_selvan'
	| 'tick_g1'
	| 'tick_g2'
	| 'tick_g3'
	| 'sign_dec'
	| 'sign_dp';

export interface FieldLayout {
	x: number;
	y: number;
	/** Text: font size. Tick: tick width. Image: image width. */
	size: number;
	/** Text only: x is the left edge or the centre of the text. */
	align?: 'left' | 'center';
	hidden?: boolean;
}

export interface CertificateConfig {
	/** Text and tick colour, e.g. #2d3a64. */
	color: string;
	/** YYYY-MM-DD; empty = the day the certificate is downloaded. */
	held_on: string;
	/** Print "Veda Chanting – Boys" (true) or just "Veda Chanting" (false). */
	show_gender: boolean;
	fields: Record<FieldKey, FieldLayout>;
}

export const FIELDS: { key: FieldKey; kind: FieldKind }[] = [
	{ key: 'name', kind: 'text' },
	{ key: 'tick_selvi', kind: 'tick' },
	{ key: 'tick_selvan', kind: 'tick' },
	{ key: 'tick_g1', kind: 'tick' },
	{ key: 'tick_g2', kind: 'tick' },
	{ key: 'tick_g3', kind: 'tick' },
	{ key: 'event', kind: 'text' },
	{ key: 'held_on', kind: 'text' },
	{ key: 'sign_dec', kind: 'image' },
	{ key: 'sign_dp', kind: 'image' }
];

export const kindOf = (key: FieldKey): FieldKind => FIELDS.find((f) => f.key === key)!.kind;

/** Starting positions matched to the sample certificate; adjust in the editor. */
export const DEFAULT_CONFIG: CertificateConfig = {
	color: '#2d3a64',
	held_on: '',
	show_gender: true,
	fields: {
		name: { x: 0.33, y: 0.737, size: 0.026, align: 'left' },
		tick_selvi: { x: 0.185, y: 0.722, size: 0.028 },
		tick_selvan: { x: 0.275, y: 0.722, size: 0.028 },
		tick_g1: { x: 0.641, y: 0.751, size: 0.024 },
		tick_g2: { x: 0.671, y: 0.751, size: 0.024 },
		tick_g3: { x: 0.709, y: 0.751, size: 0.024 },
		event: { x: 0.5, y: 0.834, size: 0.024, align: 'center' },
		held_on: { x: 0.495, y: 0.859, size: 0.022, align: 'left' },
		sign_dec: { x: 0.32, y: 0.885, size: 0.17 },
		sign_dp: { x: 0.725, y: 0.885, size: 0.15 }
	}
};

const clamp = (n: unknown, lo: number, hi: number, fallback: number) =>
	typeof n === 'number' && Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : fallback;

/** Saved config merged over the defaults, with every number kept in range. */
export function normalizeConfig(raw: unknown): CertificateConfig {
	const r = (raw && typeof raw === 'object' ? raw : {}) as Partial<CertificateConfig>;
	const fields = {} as Record<FieldKey, FieldLayout>;
	for (const { key, kind } of FIELDS) {
		const d = DEFAULT_CONFIG.fields[key];
		const f = (r.fields?.[key] ?? {}) as Partial<FieldLayout>;
		fields[key] = {
			x: clamp(f.x, 0, 1, d.x),
			y: clamp(f.y, 0, 1, d.y),
			size: clamp(f.size, 0.005, kind === 'image' ? 0.6 : 0.2, d.size),
			...(kind === 'text' ? { align: f.align === 'center' ? 'center' : 'left' } : {}),
			hidden: f.hidden === true
		};
	}
	return {
		color:
			typeof r.color === 'string' && /^#[0-9a-f]{6}$/i.test(r.color)
				? r.color
				: DEFAULT_CONFIG.color,
		held_on:
			typeof r.held_on === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(r.held_on) ? r.held_on : '',
		show_gender: r.show_gender !== false,
		fields
	};
}

/** "Veda Chanting – Boys" → "Veda Chanting" when Boys / Girls should not be printed. */
export const eventLabel = (event: string, showGender: boolean) =>
	showGender ? event : event.replace(/\s*[–—-]\s*(Boys|Girls)\s*$/i, '');

export interface CertificatePerson {
	name: string;
	gender: 'M' | 'F';
	/** 1, 2 or 3 */
	group: number | null;
	event: string;
}

/** "1 December 2026"; an empty held-on date means today (in India). */
export function heldOnText(heldOn: string, now = new Date()): string {
	const date = heldOn ? new Date(`${heldOn}T12:00:00+05:30`) : now;
	return new Intl.DateTimeFormat('en-IN', {
		day: 'numeric',
		month: 'long',
		year: 'numeric',
		timeZone: 'Asia/Kolkata'
	}).format(date);
}

/** Which fields are drawn for one person, and what text they carry. */
export function fieldValues(
	p: CertificatePerson,
	heldOn: string,
	now = new Date()
): Partial<Record<FieldKey, string | true>> {
	return {
		name: p.name,
		event: p.event,
		held_on: heldOnText(heldOn, now),
		[p.gender === 'F' ? 'tick_selvi' : 'tick_selvan']: true,
		...(p.group && p.group >= 1 && p.group <= 3 ? { [`tick_g${p.group}`]: true } : {}),
		sign_dec: true,
		sign_dp: true
	};
}

/** Group number from a group code or name such as "grp3" / "Group 3". */
export const groupNumber = (s: string | null | undefined) => {
	const n = Number(/\d/.exec(s ?? '')?.[0]);
	return Number.isInteger(n) && n > 0 ? n : null;
};
