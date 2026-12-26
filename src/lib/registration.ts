/** Shapes returned by samithi_form_data() / samithi_registrations() in SQL. */
export type Gender = 'M' | 'F';
export type Prize = 'first' | 'second' | 'third';
export const PRIZES: readonly Prize[] = ['first', 'second', 'third'];

export interface FormEvent {
	id: string;
	code: string;
	name: string;
	participation: 'individual' | 'team';
}
export interface FormGroup {
	id: string;
	code: string;
	name: string;
	events: FormEvent[];
}
export interface FormData {
	samithi: { id: string; name: string } | null;
	registration_open: boolean;
	groups: FormGroup[];
}

export interface Registration {
	id: string;
	name: string;
	group_id: string;
	group: string;
	gender: Gender;
	dob: string | null;
	doj: string | null;
	group2_exam: boolean;
	event1_id: string | null;
	event1: string | null;
	event1_prize: Prize | null;
	event2_id: string | null;
	event2: string | null;
	event2_prize: Prize | null;
	team_event_id: string | null;
	team_event: string | null;
	team_prize: Prize | null;
	group_event_id: string | null;
	group_event: string | null;
	group_event_prize: Prize | null;
	code: string | null;
	/** From the attendance page: certificates are only for children marked present. */
	attendance: 'present' | 'absent' | null;
	created_at: string;
	/** Optional: the certificate is emailed here when the child is marked Present. */
	email: string | null;
	email_status: 'pending' | 'sending' | 'sent' | 'failed' | null;
}

/** Group 1/2/3 (the groups a child belongs to); team and group events live in their own groups. */
export const childGroups = (groups: FormGroup[]) => groups.filter((g) => /\d/.test(g.code));
export const teamGroup = (groups: FormGroup[]) => groups.find((g) => g.code === 'team');
export const groupEventGroup = (groups: FormGroup[]) => groups.find((g) => g.code === 'gevent');

/** Boys-only events end in "boys", girls-only in "girls"; everything else is open to both. */
export function allowedFor(event: FormEvent, gender: Gender | ''): boolean {
	if (event.code.endsWith('boys')) return gender === 'M';
	if (event.code.endsWith('girls')) return gender === 'F';
	return true;
}

export const eventsFor = (group: FormGroup | undefined, gender: Gender | '') =>
	(group?.events ?? []).filter((e) => allowedFor(e, gender));
