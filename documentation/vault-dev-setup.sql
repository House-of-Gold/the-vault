-- The Vault Dev: copy of the production setup (read on 7 Dec 2026)
-- Run ONLY in the "The Vault Dev" project.
-- In production it stops at the first CREATE TYPE (already exists) and changes nothing.
-- Everything runs in one transaction: if any line fails, nothing is applied.

begin;

-- 1. Types ---------------------------------------------------------------
create type public.item_status as enum ('in_stock', 'sold', 'deleted');
create type public.user_role   as enum ('admin', 'seller');

-- 2. Tables --------------------------------------------------------------
create table public.profiles (
  id           uuid primary key default auth.uid(),
  role         public.user_role not null,
  display_name text
);

create table public.app_settings (
  key   text    primary key,
  value numeric not null,
  constraint seller_discount_range check (
    key <> 'seller_max_discount_percent'
    or (value >= 0 and value <= 100)
  )
);

create table public.items (
  id          uuid primary key default gen_random_uuid(),
  code        text not null,
  name        text not null,
  category    text not null,
  cost        numeric,
  price       numeric not null,
  currency    text,
  status      public.item_status default 'in_stock',
  acquired_at date default current_date,
  sold_at     timestamptz,
  photo_path  text,
  notes       text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  expositor   smallint not null,
  sold_by     uuid,
  sold_price  numeric,
  constraint items_code_key      unique (code),
  constraint category_not_empty  check (btrim(category) <> ''),
  constraint expositor_range     check (expositor >= 1 and expositor <= 9),
  constraint items_sold_by_fkey  foreign key (sold_by) references auth.users (id)
);

alter table public.profiles     enable row level security;
alter table public.app_settings enable row level security;
alter table public.items        enable row level security;

-- 3. Trigger function + trigger -------------------------------------------
create or replace function public.set_updated_at()
 returns trigger
 language plpgsql
as $function$
declare
  v_role  text;
  v_pct   numeric;
  v_floor numeric;
begin
  new.updated_at = now();

  v_role := (select role::text from public.profiles where id = auth.uid());

  if v_role = 'seller' then
    if new.id          is distinct from old.id
    or new.code        is distinct from old.code
    or new.name        is distinct from old.name
    or new.category    is distinct from old.category
    or new.cost        is distinct from old.cost
    or new.price       is distinct from old.price
    or new.currency    is distinct from old.currency
    or new.acquired_at is distinct from old.acquired_at
    or new.photo_path  is distinct from old.photo_path
    or new.notes       is distinct from old.notes
    or new.expositor   is distinct from old.expositor
    or new.created_at  is distinct from old.created_at
    then
      raise exception 'Sellers cannot change item details'
        using errcode = '42501';
    end if;

    if new.status = 'sold' and old.status <> 'sold' then
      select value into v_pct
      from public.app_settings
      where key = 'seller_max_discount_percent';

      if v_pct is null then
        raise exception 'Seller discount limit is not configured'
          using errcode = 'VD002';
      end if;

      v_floor := round(new.price * (1 - v_pct / 100), 2);

      if coalesce(new.sold_price, new.price) < v_floor then
        raise exception 'Sold price is below the maximum discount allowed'
          using errcode = 'VD001';
      end if;
    end if;
  end if;

  if new.status = 'sold' and old.status <> 'sold' then
    if coalesce(new.sold_price, new.price) > new.price then
      raise exception 'Sold price cannot be higher than the listed price'
        using errcode = 'VD003';
    end if;
  end if;

  if new.status = 'sold' and old.status != 'sold' then
    new.sold_at = now();
    new.sold_by = auth.uid();
    if new.sold_price is null then
      new.sold_price = new.price;
    end if;
  end if;

  if new.status = 'in_stock' and old.status = 'sold' then
    new.sold_by = null;
  end if;

  return new;
end;
$function$;

create trigger items_set_updated_at
  before update on public.items
  for each row execute function public.set_updated_at();

-- 4. View (reads go through it; cost and sold_by are admin only) -----------
create view public.items_view as
 select i.id,
        i.code,
        i.name,
        i.category,
        i.price,
        i.currency,
        i.status,
        i.acquired_at,
        i.sold_at,
        i.photo_path,
        i.notes,
        i.expositor,
        i.created_at,
        i.updated_at,
        case
          when (select p2.role from public.profiles p2 where p2.id = auth.uid()) = 'admin'
          then i.cost
          else null::numeric
        end as cost,
        i.sold_price,
        case
          when (select p2.role from public.profiles p2 where p2.id = auth.uid()) = 'admin'
          then p.display_name
          else null::text
        end as sold_by
   from public.items i
   left join public.profiles p on p.id = i.sold_by;

-- 5. RLS policies ----------------------------------------------------------
create policy "Each user access only its own row"
  on public.profiles for select to authenticated
  using (id = auth.uid());

create policy "Authenticated users can read settings"
  on public.app_settings for select to authenticated
  using (true);

create policy "Only admin can change settings"
  on public.app_settings for update to authenticated
  using      ((select p.role from public.profiles p where p.id = auth.uid()) = 'admin')
  with check ((select p.role from public.profiles p where p.id = auth.uid()) = 'admin');

create policy "Allow authenticated users to read items"
  on public.items for select to authenticated
  using (true);

create policy "Allow only admin to INSERT row"
  on public.items for insert to authenticated
  with check ((select p.role from public.profiles p where p.id = auth.uid()) = 'admin');

create policy "Allow only admin to UPDATE a row"
  on public.items for update to authenticated
  using      ((select p.role from public.profiles p where p.id = auth.uid()) = 'admin')
  with check ((select p.role from public.profiles p where p.id = auth.uid()) = 'admin');

create policy "Allow only admin to DELETE row"
  on public.items for delete to authenticated
  using ((select p.role from public.profiles p where p.id = auth.uid()) = 'admin');

create policy "Seller can mark item as sold"
  on public.items for update to authenticated
  using (
    status = 'in_stock'
    and (select p.role from public.profiles p where p.id = auth.uid()) = 'seller'
  )
  with check (
    status = 'sold'
    and (select p.role from public.profiles p where p.id = auth.uid()) = 'seller'
  );

create policy "Seller can undo a sale"
  on public.items for update to authenticated
  using (
    status = 'sold'
    and (select p.role from public.profiles p where p.id = auth.uid()) = 'seller'
  )
  with check (
    status = 'in_stock'
    and (select p.role from public.profiles p where p.id = auth.uid()) = 'seller'
  );

-- 6. Grants (clean slate, then only what the app needs) ----------------------
-- anon gets nothing. authenticated cannot read items.cost or delete rows.
revoke all on public.items, public.items_view, public.profiles, public.app_settings
  from anon, authenticated, service_role;

grant insert, update on public.items to authenticated;
grant select (id, code, name, category, price, currency, status, acquired_at,
              sold_at, photo_path, notes, created_at, updated_at, expositor,
              sold_by, sold_price)
  on public.items to authenticated;

grant select on public.items_view    to authenticated;
grant select on public.profiles      to authenticated;
grant select on public.app_settings  to authenticated;
grant update (value) on public.app_settings to authenticated;

-- 7. Storage bucket + policies -------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('item-photos', 'item-photos', true, 5242880, array['image/*']);

create policy "Admin is allowed to INSERT photos 13j4whn_0"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'item-photos'
    and (select p.role from public.profiles p where p.id = auth.uid()) = 'admin'
  );

create policy "Admin is allowed to DELETE photos 13j4whn_0"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'item-photos'
    and (select p.role from public.profiles p where p.id = auth.uid()) = 'admin'
  );

-- 8. Settings row ----------------------------------------------------------------
insert into public.app_settings (key, value)
values ('seller_max_discount_percent', 10);

commit;
