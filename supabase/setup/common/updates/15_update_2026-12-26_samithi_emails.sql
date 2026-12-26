-- COMMON: run in BOTH Supabase projects, after 14.
-- Email on each Samithi; results + feedback PDFs emailed to Samithis. Safe to run again.

-- Samithi emails: each Samithi can have an email address; once results are final the
-- admin sends every Samithi its own results + feedback PDFs. One status row per Samithi.

alter table public.samithis add column if not exists email text;
alter table public.samithis drop constraint if exists samithis_email_check;
alter table public.samithis add constraint samithis_email_check
  check (email is null or (char_length(email) <= 200 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'));

create table if not exists public.samithi_result_emails (
  samithi_id uuid primary key references public.samithis (id) on delete cascade,
  email text not null,
  status text not null default 'sending' check (status in ('sending', 'sent', 'failed')),
  attempts integer not null default 0,
  last_error text,
  resend_id text,
  sent_at timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.samithi_result_emails enable row level security;
drop policy if exists samithi_result_emails_admin on public.samithi_result_emails;
create policy samithi_result_emails_admin on public.samithi_result_emails for all to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
grant select, insert, update, delete on public.samithi_result_emails to authenticated;

-- Admin → Samithis: set or clear a Samithi's email.
create or replace function public.admin_set_samithi_email(p_samithi_id uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_email text := nullif(lower(btrim(coalesce(p_email, ''))), '');
begin
  if not public.is_admin() then
    raise exception 'FORBIDDEN';
  end if;
  if v_email is not null and (char_length(v_email) > 200
     or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
    raise exception 'INVALID_EMAIL';
  end if;
  update public.samithis set email = v_email where id = p_samithi_id;
  if not found then
    raise exception 'NOT_FOUND';
  end if;
end;
$$;

revoke execute on function public.admin_set_samithi_email(uuid, text) from public, anon;
grant execute on function public.admin_set_samithi_email(uuid, text) to authenticated;
