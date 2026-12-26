import { loadAttendance } from '#lib/server/attendance.ts';
import type { PageServerLoad } from './$types';

export const load: PageServerLoad = async ({ locals }) => loadAttendance(locals.supabase);
