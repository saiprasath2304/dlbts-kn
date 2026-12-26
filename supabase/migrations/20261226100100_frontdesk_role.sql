-- New login role for the front desk (attendance + certificates only).
-- Must be committed on its own before it is used (next file).
alter type public.app_role add value if not exists 'frontdesk';
