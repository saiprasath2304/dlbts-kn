import { json } from '@sveltejs/kit';
import { z } from 'zod';
import { errorCode } from '#lib/server/errors.ts';
import { sendCertificateEmails } from '#lib/server/certificate-email.ts';
import type { RequestHandler } from '@sveltejs/kit';

const Body = z.object({
	participant_id: z.uuid(),
	status: z.enum(['present', 'absent']).nullable()
});

/**
 * Mark a participant present / absent (null clears it). Saved as soon as it is ticked.
 * Used by /api/admin/attendance and /api/desk/attendance; the database checks the role.
 */
export const attendancePost: RequestHandler = async ({ request, locals }) => {
	let body: z.infer<typeof Body>;
	try {
		body = Body.parse(await request.json());
	} catch {
		return json({ code: 'INVALID_REQUEST' }, { status: 400 });
	}
	const { data, error } = await locals.supabase.rpc('admin_set_attendance', {
		p_participant_id: body.participant_id,
		p_status: body.status
	});
	if (error) return json({ code: errorCode(error).code }, { status: 400 });
	// Marked Present: email the certificate now (the database has queued it if there is an email).
	const email =
		body.status === 'present'
			? await sendCertificateEmails(locals, { participantId: body.participant_id, limit: 5 })
			: null;
	return json({ ...(data as object), email });
};
