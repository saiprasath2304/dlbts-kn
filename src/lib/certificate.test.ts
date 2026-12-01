import { describe, expect, it } from 'vitest';
import {
	DEFAULT_CONFIG,
	eventLabel,
	fieldValues,
	groupNumber,
	heldOnText,
	normalizeConfig
} from './certificate.ts';

describe('certificate', () => {
	it('ticks Selvi for girls, Selvan for boys, and the right group', () => {
		const girl = fieldValues({ name: 'Asha', gender: 'F', group: 2, event: 'Drawing' }, '');
		expect(girl.tick_selvi).toBe(true);
		expect(girl.tick_selvan).toBeUndefined();
		expect(girl.tick_g2).toBe(true);
		expect(girl.tick_g1).toBeUndefined();
		const boy = fieldValues({ name: 'Ravi', gender: 'M', group: 3, event: 'Quiz' }, '');
		expect(boy.tick_selvan).toBe(true);
		expect(boy.tick_g3).toBe(true);
	});
	it('uses the held-on date, or today when it is empty', () => {
		expect(heldOnText('2026-12-14')).toBe('14 December 2026');
		expect(heldOnText('', new Date('2026-12-01T10:00:00+05:30'))).toBe('1 December 2026');
	});
	it('fills missing or broken layout values from the defaults', () => {
		const c = normalizeConfig({ color: 'red', fields: { name: { x: 5, y: 0.5, size: 'x' } } });
		expect(c.color).toBe(DEFAULT_CONFIG.color);
		expect(c.fields.name).toMatchObject({ x: 1, y: 0.5, size: DEFAULT_CONFIG.fields.name.size });
		expect(c.fields.sign_dp).toMatchObject(DEFAULT_CONFIG.fields.sign_dp);
	});
	it('drops Boys / Girls from the event name only when asked', () => {
		expect(eventLabel('Veda Chanting – Boys', true)).toBe('Veda Chanting – Boys');
		expect(eventLabel('Veda Chanting – Boys', false)).toBe('Veda Chanting');
		expect(eventLabel('Altar Decoration – Girls', false)).toBe('Altar Decoration');
		expect(eventLabel('Just A Minute (JAM) – Tamil', false)).toBe('Just A Minute (JAM) – Tamil');
		expect(normalizeConfig({}).show_gender).toBe(true);
	});
	it('reads the group number from a code or a name', () => {
		expect(groupNumber('grp3')).toBe(3);
		expect(groupNumber('Group 1')).toBe(1);
		expect(groupNumber('Team Events')).toBeNull();
	});
});
