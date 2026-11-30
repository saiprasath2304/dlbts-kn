-- =============================================================================
-- 2026-11-30: new account role for Samithi logins.
-- Kept in its own file: Postgres only lets a new enum value be used after the
-- statement that adds it has been committed.
-- =============================================================================

alter type public.app_role add value if not exists 'samithi';
