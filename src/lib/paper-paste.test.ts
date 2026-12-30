import { describe, expect, it } from 'vitest';
import { findUsername, normCode, parsePastedSheet, readNumber } from './paper-paste.ts';

// Exactly what Google Docs gave for a photographed sheet.
const SAMPLE = `judge02grp3slokaboys
.
slokaboys
Sloka Chanting - Boys Group 3. Write only numbers in the mark boxes. Tick DOB/Memento if done. Keep remarks short.
Max marks: Bhaavam 5 Tune 5 Pronunciation 10 Memory 10
Code
Participant / team
Bhaavam
Tune
Pronunciation Memory
DOB
Memento
Remarks
Ambareesh
KNG3M2027001
5
4
10
10
Very nice chanting
Vinay Kumar
KNG3M2027002
4
5
9
9
Need to improve on
some of the things`;

const criteria = [
	{ id: 'c1', name: 'Bhaavam', max_marks: 5 },
	{ id: 'c2', name: 'Tune', max_marks: 5 },
	{ id: 'c3', name: 'Pronunciation', max_marks: 10 },
	{ id: 'c4', name: 'Memory', max_marks: 10 }
];
const participants = [
	{ id: 'p1', code: 'KNG3M2027001', name: 'Ambareesh' },
	{ id: 'p2', code: 'KNG3M2027002', name: 'Vinay Kumar' },
	{ id: 'p3', code: 'KNG3M2027003', name: 'Absent Child' }
];

describe('pasted paper sheet', () => {
	it('maps the Google Docs text row by row in column order', () => {
		const { rows, missing } = parsePastedSheet(SAMPLE, criteria, participants, {
			judge: 'judge02grp3slokaboys',
			eventCode: 'slokaboys'
		});
		expect(rows[0]).toMatchObject({
			found: true,
			marks: { c1: '5', c2: '4', c3: '10', c4: '10' },
			remark: 'Very nice chanting',
			problems: []
		});
		expect(rows[1]).toMatchObject({
			found: true,
			marks: { c1: '4', c2: '5', c3: '9', c4: '9' },
			remark: 'Need to improve on some of the things',
			problems: []
		});
		expect(rows[2].found).toBe(false);
		expect(missing).toEqual(['KNG3M2027003']);
	});

	it('flags a short row and a mark above the max', () => {
		const text = 'KNG3M2027001\n5\n7\n10\nGood\nKNG3M2027002 4 5 9 9 ✓ ✓ Fine';
		const { rows } = parsePastedSheet(text, criteria, participants);
		expect(rows[0].problems.join()).toContain('1 mark(s) not read');
		expect(rows[0].problems.join()).toContain('Tune above 5');
		expect(rows[1]).toMatchObject({ dob: true, memento: true, remark: 'Fine', problems: [] });
	});

	it('forgives OCR mix-ups in codes and numbers', () => {
		expect(normCode('KNG3M2O27OO1')).toBe(normCode('KNG3M2027001'));
		expect(readNumber('l0')).toBe('10');
		expect(readNumber('8,5')).toBe('8.5');
		expect(readNumber('7.')).toBe('7');
		expect(readNumber('nice')).toBeNull();
	});

	it('finds the judge username at the top', () => {
		expect(findUsername(SAMPLE, ['judge01grp3slokaboys', 'judge02grp3slokaboys'])).toBe(
			'judge02grp3slokaboys'
		);
		expect(findUsername('nothing here', ['judge01'])).toBeNull();
	});
});
