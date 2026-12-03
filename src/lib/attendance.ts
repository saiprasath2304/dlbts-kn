export type Attendance = 'present' | 'absent' | null;

/**
 * Who judges can award marks to (same rule as participant_can_be_marked() in SQL):
 * a child only once marked Present; a team entry unless it is marked Absent,
 * because teams are not usually ticked on the attendance page.
 */
export const canBeMarked = (kind: string, attendance: string | null | undefined) =>
	kind === 'team' ? attendance !== 'absent' : attendance === 'present';
