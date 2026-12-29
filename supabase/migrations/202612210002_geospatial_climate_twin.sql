-- Optional location is owned by the submitting user; aggregates suppress small groups.
alter table public.waste_records add column if not exists community_zone text;
alter table public.waste_records add column if not exists latitude double precision;
alter table public.waste_records add column if not exists longitude double precision;
do $$ begin
  if not exists (select 1 from pg_constraint where conname='waste_records_latitude_range') then
    alter table public.waste_records add constraint waste_records_latitude_range check (latitude is null or latitude between -90 and 90);
  end if;
  if not exists (select 1 from pg_constraint where conname='waste_records_longitude_range') then
    alter table public.waste_records add constraint waste_records_longitude_range check (longitude is null or longitude between -180 and 180);
  end if;
  if not exists (select 1 from pg_constraint where conname='waste_records_coordinate_pair') then
    alter table public.waste_records add constraint waste_records_coordinate_pair check ((latitude is null) = (longitude is null));
  end if;
end $$;
create index if not exists waste_records_geo_created_idx on public.waste_records (community_zone, created_at) where latitude is not null and longitude is not null;
create index if not exists waste_records_owner_geo_idx on public.waste_records (user_id, latitude, longitude) where latitude is not null and longitude is not null;

drop view if exists public.community_hotspot_summary;
create view public.community_hotspot_summary as
with cells as (
  select coalesce(nullif(community_zone,''),'Mapped community') as community_zone,
         floor(latitude / 0.01)::bigint as lat_cell, floor(longitude / 0.01)::bigint as lon_cell,
         count(*)::bigint as submission_count, count(distinct user_id)::bigint as participating_households,
         sum(weight_kg)::double precision as total_organic_waste_kg,
         avg(weight_kg)::double precision as average_kg_per_submission
  from public.waste_records
  where category='Organic' and latitude is not null and longitude is not null
  group by 1,2,3
  having count(distinct user_id) >= 5
)
select community_zone || ' · grid ' || lat_cell || ',' || lon_cell as zone_name,
       community_zone, (lat_cell + 0.5) * 0.01 as latitude, (lon_cell + 0.5) * 0.01 as longitude,
       total_organic_waste_kg, submission_count, average_kg_per_submission,
       total_organic_waste_kg / greatest(0.01, 1.2364 * abs(cos(radians((lat_cell + 0.5) * 0.01)))) as contribution_density_per_km2,
       participating_households
from cells;
grant select on public.community_hotspot_summary to anon, authenticated;
