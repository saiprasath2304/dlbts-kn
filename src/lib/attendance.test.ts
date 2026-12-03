import { describe, expect, it } from 'vitest';
import { canBeMarked } from './attendance.ts';

describe('canBeMarked', () => {
	it('needs a child to be marked present', () => {
		expect(canBeMarked('individual', 'present')).toBe(true);
		expect(canBeMarked('individual', 'absent')).toBe(false);
		expect(canBeMarked('individual', null)).toBe(false);
	});
	it('lets a team be marked unless it is marked absent', () => {
		expect(canBeMarked('team', null)).toBe(true);
		expect(canBeMarked('team', 'present')).toBe(true);
		expect(canBeMarked('team', 'absent')).toBe(false);
	});
});
