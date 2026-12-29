-- Mobile integration: private owner storage, automatic profile/metrics maintenance,
-- and privacy-preserving public community aggregates.
alter table public.profiles add column if not exists community_area text;
create index if not exists profiles_area_idx on public.profiles(community_area) where community_area is not null;

create or replace function public.set_updated_at()
returns trigger language plpgsql set search_path = public as $$
begin new.updated_at = now(); return new; end $$;
drop trigger if exists profiles_updated_at on public.profiles;
create trigger profiles_updated_at before update on public.profiles
for each row execute function public.set_updated_at();
drop trigger if exists waste_records_updated_at on public.waste_records;
create trigger waste_records_updated_at before update on public.waste_records
for each row execute function public.set_updated_at();
drop trigger if exists food_rescue_records_updated_at on public.food_rescue_records;
create trigger food_rescue_records_updated_at before update on public.food_rescue_records
for each row execute function public.set_updated_at();
drop trigger if exists impact_metrics_updated_at on public.impact_metrics;
create trigger impact_metrics_updated_at before update on public.impact_metrics
for each row execute function public.set_updated_at();

create or replace function public.create_profile_for_auth_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''))
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile after insert on auth.users
for each row execute function public.create_profile_for_auth_user();
insert into public.profiles(id, display_name)
select id, coalesce(raw_user_meta_data ->> 'display_name', '') from auth.users
on conflict (id) do nothing;

create or replace function public.add_waste_impact_metric()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.impact_metrics(user_id, metric_month, diverted_kg, estimated_co2e_kg)
  values (new.user_id, date_trunc('month', new.created_at)::date, new.weight_kg, new.co2e_avoided_kg)
  on conflict (user_id, metric_month) do update set
    diverted_kg = public.impact_metrics.diverted_kg + excluded.diverted_kg,
    estimated_co2e_kg = public.impact_metrics.estimated_co2e_kg + excluded.estimated_co2e_kg,
    updated_at = now();
  return new;
end $$;
create or replace function public.add_rescue_impact_metric()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.impact_metrics(user_id, metric_month, rescued_kg, estimated_co2e_kg)
  values (new.user_id, date_trunc('month', new.created_at)::date, new.weight_kg, new.co2e_avoided_kg)
  on conflict (user_id, metric_month) do update set
    rescued_kg = public.impact_metrics.rescued_kg + excluded.rescued_kg,
    estimated_co2e_kg = public.impact_metrics.estimated_co2e_kg + excluded.estimated_co2e_kg,
    updated_at = now();
  return new;
end $$;
drop trigger if exists waste_metric_after_insert on public.waste_records;
create trigger waste_metric_after_insert after insert on public.waste_records
for each row execute function public.add_waste_impact_metric();
drop trigger if exists rescue_metric_after_insert on public.food_rescue_records;
create trigger rescue_metric_after_insert after insert on public.food_rescue_records
for each row execute function public.add_rescue_impact_metric();

-- Monthly public numbers appear only after five distinct accounts contributed.
create or replace view public.community_monthly_aggregates with (security_invoker = false) as
select date_trunc('month', created_at)::date as month,
       round(sum(weight_kg), 2) as diverted_kg,
       round(sum(co2e_avoided_kg), 2) as estimated_co2e_kg,
       count(*) as contributions,
       count(distinct user_id) as participating_households
from public.waste_records
group by 1
having count(distinct user_id) >= 5;
grant select on public.community_monthly_aggregates to anon, authenticated;

create or replace view public.community_hotspot_summary with (security_invoker = false) as
select p.community_area as hotspot,
       round(sum(w.weight_kg), 2) as diverted_kg,
       count(*) as contributions,
       count(distinct w.user_id) as participating_households
from public.waste_records w
join public.profiles p on p.id = w.user_id
where p.community_area is not null and length(trim(p.community_area)) > 0
group by p.community_area
having count(distinct w.user_id) >= 5;
grant select on public.community_hotspot_summary to anon, authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('waste-images', 'waste-images', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];
drop policy if exists "waste image owner insert" on storage.objects;
drop policy if exists "waste image owner select" on storage.objects;
drop policy if exists "waste image owner update" on storage.objects;
drop policy if exists "waste image owner delete" on storage.objects;
create policy "waste image owner insert" on storage.objects for insert to authenticated
with check (bucket_id = 'waste-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "waste image owner select" on storage.objects for select to authenticated
using (bucket_id = 'waste-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "waste image owner update" on storage.objects for update to authenticated
using (bucket_id = 'waste-images' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'waste-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "waste image owner delete" on storage.objects for delete to authenticated
using (bucket_id = 'waste-images' and (storage.foldername(name))[1] = auth.uid()::text);
