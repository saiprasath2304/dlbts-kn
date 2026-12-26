-- COMMON: run in BOTH Supabase projects. RUN THIS ON ITS OWN FIRST (after 11).
-- Adds the new "frontdesk" login role. Then run 13 as a separate Run.

-- New login role for the front desk (attendance + certificates only).
-- Must be committed on its own before it is used (next file).
alter type public.app_role add value if not exists 'frontdesk';
