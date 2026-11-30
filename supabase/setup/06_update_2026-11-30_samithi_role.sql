-- RUN THIS FIRST, ON ITS OWN, in Supabase -> SQL Editor (after 05_update_2026-11-01_attendance_leaderboard.sql).
-- Adds the new "samithi" login role. Then run 07 as a separate Run.

-- =============================================================================
-- 2026-11-30: new account role for Samithi logins.
-- Kept in its own file: Postgres only lets a new enum value be used after the
-- statement that adds it has been committed.
-- =============================================================================

alter type public.app_role add value if not exists 'samithi';
