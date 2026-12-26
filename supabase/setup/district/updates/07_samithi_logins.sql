-- DISTRICT ONLY. Run after common/updates/07_update_2026-11-30_samithi_registrations.sql.
-- Creates the 22 district Samithis and their logins. Safe to run again.
-- (If you ran the old single 07 file, this is already done.)

-- The 22 Samithis and their logins (username = name without spaces, password = pwd-<username>).
do $samithis$
begin
  perform public.create_samithi('Adambakkam', 1);
  perform public.create_samithi('Brindavan Nagar', 2);
  perform public.create_samithi('Chitlapakkam', 3);
  perform public.create_samithi('Chrompet', 4);
  perform public.create_samithi('Chrompet West', 5);
  perform public.create_samithi('Jayendra Nagar', 6);
  perform public.create_samithi('Kannamal Nagar', 7);
  perform public.create_samithi('Kizhkattalai', 8);
  perform public.create_samithi('Madambakkam', 9);
  perform public.create_samithi('Madipakkam', 10);
  perform public.create_samithi('Mahalakshmi Nagar', 11);
  perform public.create_samithi('Meenambakkam', 12);
  perform public.create_samithi('Moovarasampet', 13);
  perform public.create_samithi('Nanganallur Main', 14);
  perform public.create_samithi('Nanganallur South', 15);
  perform public.create_samithi('Nanmangalam', 16);
  perform public.create_samithi('Nemilichery', 17);
  perform public.create_samithi('Pallavaram', 18);
  perform public.create_samithi('Pammal', 19);
  perform public.create_samithi('Pozhichalur', 20);
  perform public.create_samithi('Ullagaram', 21);
  perform public.create_samithi('VGP Rajakilpakkam', 22);
end;
$samithis$;

-- Check: the Samithi logins
select name, username, 'pwd-' || username as password from public.samithis order by display_order;
