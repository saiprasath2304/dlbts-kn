import { describe, expect, it } from 'vitest';
import { allowedFor, childGroups, eventsFor, type FormGroup } from './registration.ts';

const ev = (code: string) => ({ id: code, code, name: code, participation: 'individual' as const });
const g2: FormGroup = {
	id: 'g2',
	code: 'grp2',
	name: 'Group 2',
	events: [ev('slokaboys'), ev('slokagirls'), ev('drawing')]
};

describe('registration events', () => {
	it('keeps boys-only and girls-only events to the right gender', () => {
		expect(allowedFor(ev('slokaboys'), 'M')).toBe(true);
		expect(allowedFor(ev('slokaboys'), 'F')).toBe(false);
		expect(eventsFor(g2, 'F').map((e) => e.code)).toEqual(['slokagirls', 'drawing']);
	});
	it('lists only numbered groups as a child’s group', () => {
		const team: FormGroup = { id: 't', code: 'team', name: 'Team Events', events: [] };
		expect(childGroups([g2, team]).map((g) => g.code)).toEqual(['grp2']);
	});
});
