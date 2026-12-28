-- Pantry keeper: run once in Supabase > SQL Editor > New query > Run
create table if not exists households(
  id uuid primary key default gen_random_uuid(),
  name text not null default 'Our pantry',
  join_code text unique not null default upper(substr(md5(random()::text),1,6)),
  created_at timestamptz default now());
create table if not exists members(
  household_id uuid references households(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade default auth.uid(),
  primary key(household_id,user_id));
create table if not exists items(
  id text primary key,
  household_id uuid not null references households(id) on delete cascade,
  name text not null, cat text, qty numeric default 0, unit text, min numeric default 0,
  exp date, updated_at timestamptz default now());
create table if not exists shop(
  id text primary key,
  household_id uuid not null references households(id) on delete cascade,
  name text not null, qty numeric, unit text, item_id text, why text,
  done boolean default false, at bigint, updated_at timestamptz default now());

create or replace function is_member(h uuid) returns boolean
language sql security definer stable set search_path=public as
$$ select exists(select 1 from members where household_id=h and user_id=auth.uid()) $$;

alter table households enable row level security;
alter table members enable row level security;
alter table items enable row level security;
alter table shop enable row level security;

drop policy if exists hh_read on households;
create policy hh_read on households for select using (is_member(id));
drop policy if exists hh_update on households;
create policy hh_update on households for update using (is_member(id));
drop policy if exists mem_read on members;
create policy mem_read on members for select using (is_member(household_id));
drop policy if exists mem_leave on members;
create policy mem_leave on members for delete using (user_id=auth.uid());
drop policy if exists items_all on items;
create policy items_all on items for all using (is_member(household_id)) with check (is_member(household_id));
drop policy if exists shop_all on shop;
create policy shop_all on shop for all using (is_member(household_id)) with check (is_member(household_id));

create or replace function create_household(hname text) returns households
language plpgsql security definer set search_path=public as $$
declare h households;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into households(name) values (coalesce(nullif(trim(hname),''),'Our pantry')) returning * into h;
  insert into members(household_id,user_id) values (h.id,auth.uid());
  return h;
end $$;

create or replace function join_household(code text) returns households
language plpgsql security definer set search_path=public as $$
declare h households;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select * into h from households where join_code=upper(trim(code));
  if h.id is null then raise exception 'No pantry with that code'; end if;
  insert into members(household_id,user_id) values (h.id,auth.uid()) on conflict do nothing;
  return h;
end $$;

alter table items replica identity full;
alter table shop replica identity full;
do $$ begin
  alter publication supabase_realtime add table items;
exception when others then null; end $$;
do $$ begin
  alter publication supabase_realtime add table shop;
exception when others then null; end $$;
