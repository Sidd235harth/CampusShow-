-- CampusShow Phase 1 schema and demo data.
-- Run this entire file in Supabase Dashboard > SQL Editor.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.events (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  type text not null check (type in ('fest', 'seminar', 'workshop', 'club_event')),
  description text not null default '',
  image_url text,
  -- Duration is stored in minutes.
  duration integer not null check (duration > 0),
  category text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.venues (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  location text not null,
  has_seat_map boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.shows (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  venue_id uuid not null references public.venues(id) on delete restrict,
  starts_at timestamptz not null,
  price numeric(10, 2) not null check (price >= 0),
  created_at timestamptz not null default now(),
  unique (event_id, venue_id, starts_at)
);

create table if not exists public.show_seats (
  id uuid primary key default gen_random_uuid(),
  show_id uuid not null references public.shows(id) on delete cascade,
  "row" text not null,
  number integer not null check (number > 0),
  category text not null,
  price numeric(10, 2) not null check (price >= 0),
  status text not null default 'available' check (status in ('available', 'held', 'booked')),
  held_by uuid references auth.users(id) on delete set null,
  held_until timestamptz,
  created_at timestamptz not null default now(),
  unique (show_id, "row", number),
  check (
    (status = 'held' and held_by is not null and held_until is not null)
    or (status <> 'held' and held_by is null and held_until is null)
  )
);

create table if not exists public.bookings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  show_id uuid not null references public.shows(id) on delete restrict,
  total numeric(10, 2) not null check (total >= 0),
  status text not null default 'pending' check (status in ('pending', 'confirmed', 'cancelled')),
  qr_code text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.booking_seats (
  booking_id uuid not null references public.bookings(id) on delete cascade,
  show_seat_id uuid not null references public.show_seats(id) on delete restrict,
  primary key (booking_id, show_seat_id),
  unique (show_seat_id)
);

create index if not exists shows_event_starts_at_idx on public.shows (event_id, starts_at);
create index if not exists shows_venue_starts_at_idx on public.shows (venue_id, starts_at);
create index if not exists show_seats_show_status_idx on public.show_seats (show_id, status);
create index if not exists bookings_user_created_at_idx on public.bookings (user_id, created_at desc);

-- The app reads this safe projection instead of exposing hold owner/timestamp.
-- Expired holds appear available without requiring client-side interpretation.
create or replace view public.show_seat_inventory
with (security_invoker = false) as
select
  ss.id,
  ss.show_id,
  ss."row",
  ss.number,
  ss.category,
  ss.price,
  case
    when ss.status = 'held' and ss.held_until <= now() then 'available'
    else ss.status
  end as status
from public.show_seats ss;

alter table public.events enable row level security;
alter table public.venues enable row level security;
alter table public.shows enable row level security;
alter table public.show_seats enable row level security;
alter table public.bookings enable row level security;
alter table public.booking_seats enable row level security;

drop policy if exists "events are readable" on public.events;
create policy "events are readable" on public.events
  for select to anon, authenticated using (true);
drop policy if exists "venues are readable" on public.venues;
create policy "venues are readable" on public.venues
  for select to anon, authenticated using (true);
drop policy if exists "shows are readable" on public.shows;
create policy "shows are readable" on public.shows
  for select to anon, authenticated using (true);

drop policy if exists "users read their bookings" on public.bookings;
create policy "users read their bookings" on public.bookings
  for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "users read seats for their bookings" on public.booking_seats;
create policy "users read seats for their bookings" on public.booking_seats
  for select to authenticated using (
    exists (
      select 1 from public.bookings b
      where b.id = booking_id and b.user_id = (select auth.uid())
    )
  );

-- No client role gets direct seat or booking writes. Phase 3 adds narrowly
-- scoped SECURITY DEFINER RPCs for hold, confirm, and release operations.
revoke all on public.show_seats from anon, authenticated;
revoke all on public.bookings from anon, authenticated;
revoke all on public.booking_seats from anon, authenticated;
grant select on public.events, public.venues, public.shows to anon, authenticated;
revoke all on public.show_seat_inventory from public, anon, authenticated;
grant select on public.show_seat_inventory to anon, authenticated;
grant select on public.bookings, public.booking_seats to authenticated;

-- Seed data is stable and idempotent. Dates are scheduled in India Standard Time.
insert into public.events (id, title, type, description, image_url, duration, category) values
  ('10000000-0000-4000-8000-000000000001', 'Campus Spring Fest', 'fest', 'A day of live music, food stalls, and campus performances.', 'https://images.unsplash.com/photo-1459749411175-04bf5292ceea?auto=format&fit=crop&w=1200&q=80', 360, 'Music'),
  ('10000000-0000-4000-8000-000000000002', 'Ideas That Build', 'seminar', 'A practical conversation with founders and student innovators.', 'https://images.unsplash.com/photo-1475721027785-f74eccf877e2?auto=format&fit=crop&w=1200&q=80', 120, 'Talks'),
  ('10000000-0000-4000-8000-000000000003', 'Design Thinking Lab', 'workshop', 'A hands-on workshop for turning campus problems into prototypes.', 'https://images.unsplash.com/photo-1516321318423-f06f85e504b3?auto=format&fit=crop&w=1200&q=80', 150, 'Workshop'),
  ('10000000-0000-4000-8000-000000000004', 'Robotics Club Demo Day', 'club_event', 'See student-built robots, demos, and the club project showcase.', 'https://images.unsplash.com/photo-1485827404703-89b55fcc595e?auto=format&fit=crop&w=1200&q=80', 90, 'Technology'),
  ('10000000-0000-4000-8000-000000000005', 'Open Mic Under the Stars', 'club_event', 'An open-air evening of poetry, acoustic sets, and comedy.', 'https://images.unsplash.com/photo-1506157786151-b8491531f063?auto=format&fit=crop&w=1200&q=80', 180, 'Performing Arts'),
  ('10000000-0000-4000-8000-000000000006', 'Code for Campus', 'fest', 'A friendly student hack night focused on useful campus tools.', 'https://images.unsplash.com/photo-1518770660439-4636190af475?auto=format&fit=crop&w=1200&q=80', 240, 'Technology')
on conflict (id) do update set
  title = excluded.title,
  type = excluded.type,
  description = excluded.description,
  image_url = excluded.image_url,
  duration = excluded.duration,
  category = excluded.category;

insert into public.venues (id, name, location, has_seat_map) values
  ('20000000-0000-4000-8000-000000000001', 'Main Auditorium', 'North Campus · Block A', true),
  ('20000000-0000-4000-8000-000000000002', 'Seminar Hall', 'Library Building · Level 2', true),
  ('20000000-0000-4000-8000-000000000003', 'Open-Air Stage', 'Central Quad', false)
on conflict (id) do update set
  name = excluded.name,
  location = excluded.location,
  has_seat_map = excluded.has_seat_map;

insert into public.shows (id, event_id, venue_id, starts_at, price) values
  ('30000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000003', '2027-01-15 17:00:00+05:30', 250),
  ('30000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000003', '2027-01-16 17:00:00+05:30', 250),
  ('30000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', '2027-01-20 11:00:00+05:30', 100),
  ('30000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', '2027-01-20 15:00:00+05:30', 100),
  ('30000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000002', '2027-01-22 10:00:00+05:30', 150),
  ('30000000-0000-4000-8000-000000000006', '10000000-0000-4000-8000-000000000003', '20000000-0000-4000-8000-000000000002', '2027-01-22 14:00:00+05:30', 150),
  ('30000000-0000-4000-8000-000000000007', '10000000-0000-4000-8000-000000000004', '20000000-0000-4000-8000-000000000001', '2027-01-24 10:00:00+05:30', 80),
  ('30000000-0000-4000-8000-000000000008', '10000000-0000-4000-8000-000000000004', '20000000-0000-4000-8000-000000000001', '2027-01-24 14:00:00+05:30', 80),
  ('30000000-0000-4000-8000-000000000009', '10000000-0000-4000-8000-000000000005', '20000000-0000-4000-8000-000000000003', '2027-01-28 18:30:00+05:30', 120),
  ('30000000-0000-4000-8000-000000000010', '10000000-0000-4000-8000-000000000005', '20000000-0000-4000-8000-000000000003', '2027-01-29 18:30:00+05:30', 120),
  ('30000000-0000-4000-8000-000000000011', '10000000-0000-4000-8000-000000000006', '20000000-0000-4000-8000-000000000001', '2027-02-02 18:00:00+05:30', 50),
  ('30000000-0000-4000-8000-000000000012', '10000000-0000-4000-8000-000000000006', '20000000-0000-4000-8000-000000000001', '2027-02-03 18:00:00+05:30', 50)
on conflict (id) do update set
  event_id = excluded.event_id,
  venue_id = excluded.venue_id,
  starts_at = excluded.starts_at,
  price = excluded.price;

-- Seat inventory is per show. The open-air venue intentionally has no seat rows.
insert into public.show_seats (show_id, "row", number, category, price)
select
  s.id,
  chr(64 + rows.row_number),
  seats.seat_number,
  case when rows.row_number <= 2 then 'Premium' else 'Standard' end,
  s.price + case when rows.row_number <= 2 then 100 else 0 end
from public.shows s
join public.venues v on v.id = s.venue_id
cross join lateral generate_series(1, case when v.name = 'Main Auditorium' then 5 else 4 end) as rows(row_number)
cross join lateral generate_series(1, case when v.name = 'Main Auditorium' then 8 else 6 end) as seats(seat_number)
where v.has_seat_map
on conflict (show_id, "row", number) do nothing;
