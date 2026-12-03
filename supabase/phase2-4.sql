-- CampusShow booking phase. Safe to run repeatedly after schema.sql.
begin;

alter table public.shows add column if not exists total_capacity integer not null default 100;
alter table public.shows drop constraint if exists shows_total_capacity_check;
alter table public.shows add constraint shows_total_capacity_check check (total_capacity >= 0);
alter table public.bookings add column if not exists quantity integer not null default 1;
alter table public.bookings drop constraint if exists bookings_quantity_check;
alter table public.bookings add constraint bookings_quantity_check check (quantity > 0);

-- Seat inventory is visible to authenticated users; mutation stays inside the RPCs.
drop policy if exists "signed in users read show seats" on public.show_seats;
create policy "signed in users read show seats" on public.show_seats
  for select to authenticated using (true);
grant select on public.show_seats to authenticated;
revoke all on public.show_seat_inventory from public, anon, authenticated;
grant select on public.show_seat_inventory to authenticated;
revoke insert, update, delete on public.show_seats, public.bookings, public.booking_seats from anon, authenticated;

create or replace function public.hold_seats(show_id uuid, seat_ids uuid[])
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_user uuid := auth.uid(); v_show_id uuid := show_id; v_seat_ids uuid[] := seat_ids; v_count integer; v_bad integer;
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  if v_seat_ids is null or cardinality(v_seat_ids) = 0 then raise exception 'Select at least one seat'; end if;
  if cardinality(v_seat_ids) <> (select count(distinct x) from unnest(v_seat_ids) x) then raise exception 'Duplicate seat selection'; end if;
  perform ss.id from public.show_seats ss where ss.show_id=v_show_id and ss.id=any(v_seat_ids) order by ss.id for update;
  select count(*) into v_count from public.show_seats ss where ss.show_id=v_show_id and ss.id=any(v_seat_ids);
  if v_count <> cardinality(v_seat_ids) then raise exception 'Seat just taken'; end if;
  select count(*) into v_bad from public.show_seats ss where ss.show_id=v_show_id and ss.id=any(v_seat_ids)
    and (ss.status='booked' or (ss.status='held' and ss.held_until>now() and ss.held_by<>v_user));
  if v_bad > 0 then raise exception 'Seat just taken'; end if;
  update public.show_seats as ss set status='held',held_by=v_user,held_until=now()+interval '8 minutes'
    where ss.show_id=v_show_id and ss.id=any(v_seat_ids);
end; $$;

create or replace function public.confirm_booking(show_id uuid, seat_ids uuid[])
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare v_user uuid := auth.uid(); v_show_id uuid := show_id; v_seat_ids uuid[] := seat_ids; v_count integer; v_total numeric; v_booking uuid; v_qr text;
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  if v_seat_ids is null or cardinality(v_seat_ids)=0 then raise exception 'No seats supplied'; end if;
  perform ss.id from public.show_seats ss where ss.show_id=v_show_id and ss.id=any(v_seat_ids) order by ss.id for update;
  select count(*),coalesce(sum(ss.price),0) into v_count,v_total from public.show_seats ss
    where ss.show_id=v_show_id and ss.id=any(v_seat_ids) and ss.status='held' and ss.held_by=v_user and ss.held_until>now();
  if v_count<>cardinality(v_seat_ids) then raise exception 'Your seat hold expired or is no longer valid'; end if;
  v_qr := 'CAMPUS-'||replace(gen_random_uuid()::text,'-','');
  insert into public.bookings(user_id,show_id,total,status,qr_code) values(v_user,v_show_id,v_total,'confirmed',v_qr) returning id into v_booking;
  insert into public.booking_seats(booking_id,show_seat_id) select v_booking,x from unnest(v_seat_ids) x;
  update public.show_seats as ss set status='booked',held_by=null,held_until=null where ss.show_id=v_show_id and ss.id=any(v_seat_ids);
  return v_booking;
end; $$;

create or replace function public.release_seats(show_id uuid, seat_ids uuid[])
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_user uuid := auth.uid(); v_show_id uuid := show_id; v_seat_ids uuid[] := seat_ids;
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  if v_seat_ids is null or cardinality(v_seat_ids)=0 then return; end if;
  perform ss.id from public.show_seats ss where ss.show_id=v_show_id and ss.id=any(v_seat_ids) order by ss.id for update;
  update public.show_seats as ss set status='available',held_by=null,held_until=null
    where ss.show_id=v_show_id and ss.id=any(v_seat_ids) and ss.status='held' and ss.held_by=v_user;
end; $$;

create or replace function public.book_quantity(show_id uuid, qty integer)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare v_user uuid := auth.uid(); v_show_id uuid := show_id; v_qty integer := qty; v_capacity integer; v_sold bigint; v_price numeric; v_booking uuid; v_qr text;
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  if v_qty is null or v_qty<1 then raise exception 'Quantity must be at least one'; end if;
  select s.total_capacity,s.price into v_capacity,v_price from public.shows s
    join public.venues v on v.id=s.venue_id where s.id=v_show_id and v.has_seat_map=false for update of s;
  if not found then raise exception 'Show does not support quantity booking'; end if;
  select coalesce(sum(b.quantity),0) into v_sold from public.bookings b where b.show_id=v_show_id and b.status='confirmed';
  if v_sold+v_qty>v_capacity then raise exception 'Not enough tickets remaining'; end if;
  v_qr := 'CAMPUS-'||replace(gen_random_uuid()::text,'-','');
  insert into public.bookings(user_id,show_id,total,status,qr_code,quantity)
    values(v_user,v_show_id,v_price*v_qty,'confirmed',v_qr,v_qty) returning id into v_booking;
  return v_booking;
end; $$;

revoke all on function public.hold_seats(uuid,uuid[]) from public, anon;
revoke all on function public.confirm_booking(uuid,uuid[]) from public, anon;
revoke all on function public.release_seats(uuid,uuid[]) from public, anon;
revoke all on function public.book_quantity(uuid,integer) from public, anon;
grant execute on function public.hold_seats(uuid,uuid[]) to authenticated;
grant execute on function public.confirm_booking(uuid,uuid[]) to authenticated;
grant execute on function public.release_seats(uuid,uuid[]) to authenticated;
grant execute on function public.book_quantity(uuid,integer) to authenticated;

commit;
