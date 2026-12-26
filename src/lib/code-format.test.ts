import { describe, expect, it } from 'vitest';
import {
	DEFAULT_CODE_FORMAT,
	codeFormatProblem,
	exampleCode,
	groupToken,
	normalizeCodeFormat
} from './code-format.ts';

describe('code format', () => {
	it('default gives the codes used so far', () => {
		const f = DEFAULT_CODE_FORMAT;
		expect(exampleCode(f.child, f, { group: '3', gender: 'M', year: 2026 })).toBe('KNG3M2026001');
		expect(exampleCode(f.team, f, { year: 2026, seq: 12 })).toBe('KNT2026012');
	});

	it('state style prefix and digits', () => {
		const f = { ...DEFAULT_CODE_FORMAT, prefix: 'SLBTS', digits: 4 };
		expect(codeFormatProblem(f)).toBeNull();
		expect(exampleCode(f.child, f, { group: '2', gender: 'F', year: 2027 })).toBe(
			'SLBTSG2F20270001'
		);
	});

	it('rejects bad formats', () => {
		const ok = DEFAULT_CODE_FORMAT;
		expect(codeFormatProblem({ ...ok, prefix: 'kn ' })).toBe('prefix');
		expect(codeFormatProblem({ ...ok, digits: 9 })).toBe('digits');
		expect(codeFormatProblem({ ...ok, child: '{PREFIX}{SEQ}G' })).toBe('seq');
		expect(codeFormatProblem({ ...ok, team: '{PREFIX}{SEQ}{SEQ}' })).toBe('seq');
		expect(codeFormatProblem({ ...ok, child: '{PREFIX}/{SEQ}' })).toBe('chars');
	});

	it('normalizes stored values and group codes', () => {
		expect(normalizeCodeFormat(null)).toEqual(DEFAULT_CODE_FORMAT);
		expect(normalizeCodeFormat({ prefix: 'slbts', digits: 4 }).prefix).toBe('SLBTS');
		expect(groupToken('grp3')).toBe('3');
		expect(groupToken('sub')).toBe('SUB');
	});
});
