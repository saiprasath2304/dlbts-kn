/**
 * Turns text copied from Google Docs (Drive OCR of a photographed marking sheet)
 * back into rows: for each child, the marks in the sheet's column order, the
 * DOB / Memento ticks when they can be seen, and the remark.
 *
 * The sheet layout is known (it is our own PDF), so each participant code starts a
 * row; the numbers right after it are the marks, left to right; the rest is the remark.
 */

export interface PasteCriterion {
	id: string;
	name: string;
	max_marks: number;
}
export interface PasteParticipant {
	id: string;
	code: string;
	name: string;
}

export interface PasteRow {
	participant_id: string;
	code: string;
	name: string;
	found: boolean;
	/** criterion id -> mark as read (string, so the admin can fix it) */
	marks: Record<string, string>;
	dob: boolean;
	memento: boolean;
	remark: string;
	/** What looks wrong; empty = fine. */
	problems: string[];
}

/** Codes are compared after fixing the usual OCR mix-ups (O/0, I/1, L/1). */
export const normCode = (s: string) =>
	s
		.toUpperCase()
		.replace(/[^A-Z0-9]/g, '')
		.replace(/O/g, '0')
		.replace(/[IL]/g, '1');

/** A handwritten mark: 7, 8.5, 10 (o→0, l/I→1, comma→dot). */
export function readNumber(token: string): string | null {
	let t = token.trim().replace(/,/g, '.').replace(/[oO]/g, '0').replace(/[lI|]/g, '1');
	t = t.replace(/^[^\w]+|[^\w]+$/g, ''); // stray punctuation around the number
	return /^\d{1,4}(\.\d{1,2})?$/.test(t) ? t : null;
}

/** A tick written in a box, as OCR tends to read it. */
const TICK = /^(✓|✔|☑|✗|✘|x|X|v|V|\/|y|Y|yes|Yes|ok|OK)$/;

const words = (s: string) => s.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? [];

/** Lines that belong to the printed sheet, not to what the judge wrote. */
function isPrintedLine(
	line: string,
	headerWords: Set<string>,
	extra: { judge?: string; eventCode?: string }
): boolean {
	const l = line.trim().toLowerCase();
	if (!/[\p{L}\p{N}]/u.test(l)) return true;
	if (/max marks|write only numbers|judge signature|keep remarks short|page \d+ of \d+/.test(l))
		return true;
	if (extra.judge && l === extra.judge.toLowerCase()) return true;
	if (extra.eventCode && l === extra.eventCode.toLowerCase()) return true;
	const w = words(l);
	return w.length > 0 && w.every((x) => headerWords.has(x));
}

export function parsePastedSheet(
	text: string,
	criteria: PasteCriterion[],
	participants: PasteParticipant[],
	extra: { judge?: string; eventCode?: string; footer?: string[] } = {}
): { rows: PasteRow[]; missing: string[] } {
	const headerWords = new Set(
		[
			'code',
			'participant',
			'team',
			'dob',
			'memento',
			'remarks',
			...criteria.flatMap((c) => words(c.name))
		].map((w) => w.toLowerCase())
	);
	const footer = (extra.footer ?? []).map((f) => f.toLowerCase());
	const lines = text
		.replace(/\r/g, '')
		.split('\n')
		.filter((l) => !isPrintedLine(l, headerWords, extra))
		.filter((l) => !footer.some((f) => f && l.toLowerCase().includes(f)));
	const tokens = lines.flatMap((l) => l.split(/\s+/).filter(Boolean));

	// Where each participant's code appears (first time only).
	const byCode = new Map(participants.map((p) => [normCode(p.code), p]));
	const at: { p: PasteParticipant; i: number }[] = [];
	const seen = new Set<string>();
	tokens.forEach((tok, i) => {
		const p = byCode.get(normCode(tok));
		if (p && !seen.has(p.id)) {
			seen.add(p.id);
			at.push({ p, i });
		}
	});
	at.sort((a, b) => a.i - b.i);

	// Names are known: drop them wherever they sit (OCR often puts the name before the code).
	const nameWords = (p: PasteParticipant) => words(p.name);
	const dropName = (seg: string[], p: PasteParticipant | undefined) => {
		if (!p) return seg;
		const nw = nameWords(p);
		if (!nw.length) return seg;
		for (let s = 0; s + nw.length <= seg.length; s++) {
			if (nw.every((w, k) => words(seg[s + k]).join('') === w)) {
				return [...seg.slice(0, s), ...seg.slice(s + nw.length)];
			}
		}
		return seg;
	};

	const rows = new Map<string, PasteRow>();
	at.forEach(({ p, i }, n) => {
		const end = n + 1 < at.length ? at[n + 1].i : tokens.length;
		let seg = tokens.slice(i + 1, end);
		seg = dropName(seg, p);
		seg = dropName(seg, at[n + 1]?.p);

		const row: PasteRow = {
			participant_id: p.id,
			code: p.code,
			name: p.name,
			found: true,
			marks: {},
			dob: false,
			memento: false,
			remark: '',
			problems: []
		};
		// Marks: the numbers right after the code, in column order.
		let k = 0;
		const nums: string[] = [];
		while (k < seg.length && nums.length < criteria.length) {
			const v = readNumber(seg[k]);
			if (v === null) break;
			nums.push(v);
			k++;
		}
		nums.forEach((v, c) => (row.marks[criteria[c].id] = v));
		// Ticks: up to two tick-like tokens right after the marks (DOB, then Memento).
		const ticks: string[] = [];
		while (k < seg.length && ticks.length < 2 && TICK.test(seg[k])) ticks.push(seg[k++]);
		if (ticks.length === 2) {
			row.dob = true;
			row.memento = true;
		} else if (ticks.length === 1) {
			row.problems.push('one tick read – set DOB / Memento by hand');
		}
		row.remark = seg.slice(k).join(' ').trim();

		if (nums.length < criteria.length)
			row.problems.push(`${criteria.length - nums.length} mark(s) not read`);
		criteria.forEach((c) => {
			const v = row.marks[c.id];
			if (v !== undefined && Number(v) > c.max_marks)
				row.problems.push(`${c.name} above ${c.max_marks}`);
		});
		rows.set(p.id, row);
	});

	const missing: string[] = [];
	const all = participants.map((p) => {
		const r = rows.get(p.id);
		if (r) return r;
		missing.push(p.code);
		return {
			participant_id: p.id,
			code: p.code,
			name: p.name,
			found: false,
			marks: {},
			dob: false,
			memento: false,
			remark: '',
			problems: []
		} satisfies PasteRow;
	});
	return { rows: all, missing };
}

/** The judge whose username appears in the text (usernames are printed at the top of each sheet). */
export function findUsername(text: string, usernames: string[]): string | null {
	const tokens = new Set(text.toLowerCase().match(/[a-z0-9._-]+/g) ?? []);
	const hits = usernames.filter((u) => tokens.has(u.toLowerCase()));
	// Longest wins if one username is a prefix of another.
	return hits.sort((a, b) => b.length - a.length)[0] ?? null;
}
