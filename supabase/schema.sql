-- VINIX7 Lost & Found — complete Supabase schema for a new project.
-- Run this in Supabase Dashboard → SQL Editor. Safe to re-run.
--
-- Before running, set the allowed signup domains in
-- public.enforce_allowed_signup_email (search for "allowed_domains") to match
-- NEXT_PUBLIC_ALLOWED_EMAIL_DOMAINS. Domains must be lowercase and without @.

do $$
begin
  create type public.report_type as enum ('hilang', 'temuan');
exception
  when duplicate_object then null;
end $$;

do $$
begin
  create type public.report_status as enum ('draf', 'aktif', 'ditemukan', 'klaim', 'selesai');
exception
  when duplicate_object then null;
end $$;

do $$
begin
  create type public.claim_status as enum ('diajukan', 'ditinjau', 'disetujui', 'ditolak', 'ditutup');
exception
  when duplicate_object then null;
end $$;

-- Profiles: karyawan (default) and admin
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  phone text,
  department text,
  employee_id text,
  role text not null default 'karyawan' check (role in ('karyawan', 'admin')),
  created_at timestamptz not null default now()
);

create table if not exists public.items (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null,
  location text not null,
  found_at timestamptz not null,
  image_url text,
  diterima_di_pos boolean default false,
  description text not null,
  status text not null default 'Ditemukan',
  source_report_id uuid unique,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  report_code text not null unique,
  user_id uuid not null references auth.users(id) on delete cascade,
  type public.report_type not null,
  item_title text not null,
  category text not null,
  location text not null,
  incident_at timestamptz not null,
  public_description text not null,
  private_description text,
  image_url text,
  image_urls text[],
  diterima_di_pos boolean default false,
  contact_phone text not null,
  storage_location text,
  status public.report_status not null default 'aktif',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.claims (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items(id) on delete cascade,
  report_id uuid references public.reports(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  private_answers text not null,
  contact_phone text not null,
  decision_note text,
  status public.claim_status not null default 'diajukan',
  ticket_code text not null unique,
  pickup_location text,
  pickup_at timestamptz,
  reviewed_at timestamptz,
  approved_at timestamptz,
  handed_over_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists claims_one_active_per_user_item
  on public.claims (item_id, user_id)
  where status in ('diajukan', 'ditinjau', 'disetujui');

create unique index if not exists claims_one_approved_per_item
  on public.claims (item_id)
  where status = 'disetujui';

create table if not exists public.report_events (
  id uuid primary key default gen_random_uuid(),
  report_id uuid not null references public.reports(id) on delete cascade,
  title text not null,
  description text not null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

-- Keep the script idempotent so it can be re-applied to its own objects.
alter type public.claim_status add value if not exists 'ditutup';
alter table public.profiles add column if not exists phone text;
alter table public.profiles add column if not exists department text;
alter table public.profiles add column if not exists employee_id text;
alter table public.profiles add column if not exists role text not null default 'karyawan';
alter table public.reports add column if not exists image_url text;
alter table public.reports add column if not exists image_urls text[];
alter table public.reports add column if not exists diterima_di_pos boolean default false;
alter table public.reports add column if not exists storage_location text;
alter table public.claims alter column report_id drop not null;
alter table public.claims add column if not exists pickup_location text;
alter table public.claims add column if not exists pickup_at timestamptz;
alter table public.claims add column if not exists reviewed_at timestamptz;
alter table public.claims add column if not exists approved_at timestamptz;
alter table public.claims add column if not exists handed_over_at timestamptz;
alter table public.claims add column if not exists decision_note text;
alter table public.items add column if not exists source_report_id uuid unique;
alter table public.items add column if not exists diterima_di_pos boolean default false;
alter table public.items drop column if exists private_notes;
alter table public.items drop constraint if exists items_source_report_id_fkey;
alter table public.items add constraint items_source_report_id_fkey
  foreign key (source_report_id) references public.reports(id) on delete set null;

alter table public.profiles enable row level security;
alter table public.items enable row level security;
alter table public.reports enable row level security;
alter table public.claims enable row level security;
alter table public.report_events enable row level security;

create or replace function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where profiles.id = auth.uid()
      and profiles.role = 'admin'
  );
$$;

drop policy if exists "Profiles are visible to their owner" on public.profiles;
drop policy if exists "Users can create their profile" on public.profiles;
drop policy if exists "Users can update their profile" on public.profiles;
drop policy if exists "Staff can view profiles" on public.profiles;
drop policy if exists "Anyone can browse found items" on public.items;
drop policy if exists "Authenticated users can browse found items" on public.items;
drop policy if exists "Users can create found items" on public.items;
drop policy if exists "Staff can update items" on public.items;
drop policy if exists "Users can view their reports" on public.reports;
drop policy if exists "Users can create their reports" on public.reports;
drop policy if exists "Users can update their reports" on public.reports;
drop policy if exists "Users can delete their draft reports" on public.reports;
drop policy if exists "Staff can view reports" on public.reports;
drop policy if exists "Users can view their claims" on public.claims;
drop policy if exists "Users can create their claims" on public.claims;
drop policy if exists "Report and item owners can view claims" on public.claims;
drop policy if exists "Users and staff can view claims" on public.claims;
drop policy if exists "Staff can view and update claims" on public.claims;
drop policy if exists "Staff can update claims" on public.claims;
drop policy if exists "Users can view events for their reports" on public.report_events;
drop policy if exists "Staff can create report events" on public.report_events;

create policy "Profiles are visible to their owner"
  on public.profiles for select using (auth.uid() = id or public.is_staff());
create policy "Users can create their profile"
  on public.profiles for insert with check (auth.uid() = id);
create policy "Users can update their profile"
  on public.profiles for update
  using (auth.uid() = id)
  with check (auth.uid() = id);

create or replace function public.prevent_profile_role_escalation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Allow maintenance/bootstrap changes from SQL contexts without an authenticated end-user session.
  if auth.uid() is null then
    return new;
  end if;

  if new.role is distinct from old.role and not public.is_staff() then
    new.role := old.role;
  end if;
  return new;
end;
$$;

drop trigger if exists prevent_profile_role_escalation on public.profiles;
create trigger prevent_profile_role_escalation
before update on public.profiles
for each row execute procedure public.prevent_profile_role_escalation();

create policy "Anyone can browse found items"
  on public.items for select to anon, authenticated using (
    public.is_staff()
    or diterima_di_pos = true
    or auth.uid() = created_by
  );
create policy "Staff can update items"
  on public.items for update using (public.is_staff()) with check (public.is_staff());

create policy "Users can view their reports"
  on public.reports for select using (auth.uid() = user_id or public.is_staff());
create policy "Users can create their reports"
  on public.reports for insert with check (auth.uid() = user_id);
create policy "Users can update their reports"
  on public.reports for update using (
    public.is_staff()
    or (auth.uid() = user_id and status = 'draf')
  ) with check (
    public.is_staff()
    or (auth.uid() = user_id and status = 'draf' and diterima_di_pos = false)
  );
create policy "Users can delete their draft reports"
  on public.reports for delete using (auth.uid() = user_id and status = 'draf');

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'item-images',
  'item-images',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/heic', 'image/heif']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Public item images are viewable" on storage.objects;
drop policy if exists "Users can upload item images" on storage.objects;
drop policy if exists "Users can update their item images" on storage.objects;
drop policy if exists "Users can delete their item images" on storage.objects;

-- No select policy for item-images: prevents anonymous/authenticated enumeration via storage.list.
-- Direct public object URLs remain accessible because the bucket is public.
create policy "Users can upload item images"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'item-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "Users can update their item images"
  on storage.objects for update to authenticated
  using (bucket_id = 'item-images' and owner_id = auth.uid()::text);
create policy "Users can delete their item images"
  on storage.objects for delete to authenticated
  using (bucket_id = 'item-images' and owner_id = auth.uid()::text);

-- Unblurred originals for staff review. The bucket is private: nobody reads it
-- through the API, and the admin dashboard gets short-lived signed URLs from a
-- server action that runs with the service role after checking the staff role.
insert into storage.buckets (id, name, public)
values ('item-originals', 'item-originals', false)
on conflict (id) do update set public = false;

drop policy if exists "Users can upload original item images" on storage.objects;

create policy "Users can upload original item images"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'item-originals'
    and (storage.foldername(name))[1] = auth.uid()::text
    and (storage.foldername(name))[2] = 'original'
  );

create policy "Users and staff can view claims"
  on public.claims for select using (
    auth.uid() = user_id
    or public.is_staff()
  );
create policy "Users can create their claims"
  on public.claims for insert with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.items
      where items.id = claims.item_id
        and items.diterima_di_pos = true
        and items.status not in ('Menunggu Penyerahan', 'Klaim Disetujui', 'Selesai')
    )
  );
create policy "Staff can update claims"
  on public.claims for update to authenticated
  using (public.is_staff())
  with check (public.is_staff());

create or replace function public.schedule_claim(
  claim_id uuid,
  requested_pickup_at timestamptz
)
returns public.claims
language plpgsql
security definer
set search_path = public
as $$
declare
  updated_claim public.claims;
begin
  update public.claims
  set pickup_at = requested_pickup_at
  where id = claim_id
    and user_id = auth.uid()
    and status = 'disetujui'
    and handed_over_at is null
  returning * into updated_claim;

  if updated_claim.id is null then
    raise exception 'Klaim tidak ditemukan, belum disetujui, atau sudah diserahkan';
  end if;

  return updated_claim;
end;
$$;

grant execute on function public.schedule_claim(uuid, timestamptz) to authenticated;

create policy "Users can view events for their reports"
  on public.report_events for select using (
    public.is_staff()
    or
    exists (
      select 1 from public.reports
      where reports.id = report_events.report_id
        and reports.user_id = auth.uid()
    )
  );
create policy "Staff can create report events"
  on public.report_events for insert to authenticated
  with check (public.is_staff());

-- Auto-create employee profile on signup
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, phone, department, employee_id, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', 'Karyawan'),
    nullif(new.raw_user_meta_data ->> 'phone_number', ''),
    nullif(new.raw_user_meta_data ->> 'department', ''),
    nullif(new.raw_user_meta_data ->> 'employee_id', ''),
    'karyawan'
  )
  on conflict (id) do update set
    full_name = excluded.full_name,
    phone = coalesce(excluded.phone, public.profiles.phone),
    department = coalesce(excluded.department, public.profiles.department),
    employee_id = coalesce(excluded.employee_id, public.profiles.employee_id);

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- Server-side signup guard: reject direct Supabase Auth signUps whose email
-- domain is not on the allowlist. Keep this list in sync with
-- NEXT_PUBLIC_ALLOWED_EMAIL_DOMAINS. The client-side check in
-- src/lib/supabase/auth.ts only improves the error message; this trigger is
-- the security boundary.
create or replace function public.enforce_allowed_signup_email()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  allowed_domains text[] := array['vinix7.id'];
  email_domain text;
begin
  if new.email is null then
    raise exception 'Email is required';
  end if;

  email_domain := lower(split_part(trim(new.email), '@', 2));

  if email_domain = '' or not (email_domain = any(allowed_domains)) then
    raise exception 'Email domain is not allowed'
      using errcode = '22023'; -- invalid_parameter_value
  end if;

  return new;
end;
$$;

revoke all on function public.enforce_allowed_signup_email() from public;
revoke all on function public.enforce_allowed_signup_email() from anon;
revoke all on function public.enforce_allowed_signup_email() from authenticated;

drop trigger if exists enforce_allowed_signup_email on auth.users;
create trigger enforce_allowed_signup_email
  before insert on auth.users
  for each row
  execute function public.enforce_allowed_signup_email();

create or replace function public.publish_found_report()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  if new.type = 'temuan' then
    insert into public.items (
      title, category, location, found_at, image_url, description,
      status, source_report_id, created_by
    )
    values (
      new.item_title, new.category, new.location, new.incident_at,
      new.image_url, new.public_description,
      'Menunggu Penyerahan', new.id, new.user_id
    )
    on conflict (source_report_id) do update set
      title = excluded.title,
      category = excluded.category,
      location = excluded.location,
      found_at = excluded.found_at,
      image_url = excluded.image_url,
      description = excluded.description,
      status = 'Menunggu Penyerahan',
      diterima_di_pos = false;
  end if;
  return new;
end;
$$;

drop trigger if exists on_found_report_created on public.reports;
create trigger on_found_report_created
after insert on public.reports
for each row execute procedure public.publish_found_report();

create or replace function public.record_report_created()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.report_events (report_id, title, description, created_by)
  values (new.id, 'Laporan dibuat', 'Laporan berhasil diterima sistem.', new.user_id);
  return new;
end;
$$;

drop trigger if exists on_report_created_event on public.reports;
create trigger on_report_created_event
after insert on public.reports
for each row execute procedure public.record_report_created();

create or replace function public.handle_claim_submitted()
returns trigger
language plpgsql
security definer set search_path = public
as $$
declare
  found_report_id uuid;
begin
  update public.items
  set status = 'Menunggu Verifikasi'
  where id = new.item_id;

  select source_report_id
    into found_report_id
  from public.items
  where id = new.item_id;

  if found_report_id is not null then
    update public.reports
    set status = 'klaim', updated_at = now()
    where id = found_report_id;

    insert into public.report_events (report_id, title, description, created_by)
    values (
      found_report_id,
      'Klaim diajukan',
      'Ada pengguna yang mengajukan klaim kepemilikan. Admin perlu memverifikasi ciri privatnya.',
      new.user_id
    );
  end if;

  return new;
end;
$$;

drop trigger if exists on_claim_submitted on public.claims;
create trigger on_claim_submitted
after insert on public.claims
for each row execute procedure public.handle_claim_submitted();

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists set_reports_updated_at on public.reports;
create trigger set_reports_updated_at
before update on public.reports
for each row execute procedure public.set_updated_at();

drop trigger if exists set_claims_updated_at on public.claims;
create trigger set_claims_updated_at
before update on public.claims
for each row execute procedure public.set_updated_at();

-- Keep review/approval timestamps separate from updated_at so the claim
-- timeline stays accurate after later status changes.
create or replace function public.set_claim_approved_at()
returns trigger
language plpgsql
as $$
begin
  if new.status = 'ditinjau' and old.status is distinct from 'ditinjau' then
    new.reviewed_at = now();
  end if;

  if new.status = 'disetujui' and new.approved_at is null then
    new.approved_at = now();
  end if;
  return new;
end;
$$;

-- Enforce claim.report_id to match the claimed item's source report.
create or replace function public.enforce_claim_report_consistency()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  source_report uuid;
begin
  select items.source_report_id
    into source_report
  from public.items
  where items.id = new.item_id;

  new.report_id := source_report;
  return new;
end;
$$;

-- Normalize claim inserts: force initial state and server-generated ticket.
create or replace function public.normalize_claim_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  candidate text;
begin
  new.status := 'diajukan';
  new.reviewed_at := null;
  new.approved_at := null;
  new.pickup_at := null;
  new.pickup_location := null;
  new.handed_over_at := null;

  -- A client-supplied ticket is never trusted. Generate one here and retry on
  -- collision so every claim gets a unique server-controlled code.
  loop
    candidate := 'TKT-' || to_char(now() at time zone 'Asia/Jakarta', 'YYMMDD') || '-' || lpad((floor(random() * 9000) + 1000)::text, 4, '0');
    exit when not exists (select 1 from public.claims where ticket_code = candidate);
  end loop;
  new.ticket_code := candidate;

  return new;
end;
$$;

drop trigger if exists enforce_claim_report_consistency on public.claims;
create trigger enforce_claim_report_consistency
before insert on public.claims
for each row execute procedure public.enforce_claim_report_consistency();

drop trigger if exists normalize_claim_insert on public.claims;
create trigger normalize_claim_insert
before insert on public.claims
for each row execute procedure public.normalize_claim_insert();

drop trigger if exists set_claims_approved_at on public.claims;
create trigger set_claims_approved_at
before update on public.claims
for each row execute procedure public.set_claim_approved_at();

-- pickup_at is the requested schedule and is left intact at handover. The
-- physical handover time is recorded once in handed_over_at, so a second
-- update (including a direct REST write) cannot overwrite it.
create or replace function public.guard_claim_handover()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.handed_over_at is not null then
    new.pickup_at := old.pickup_at;
    if new.handed_over_at is distinct from old.handed_over_at then
      raise exception 'Serah terima sudah dicatat';
    end if;
  end if;

  if new.handed_over_at is distinct from old.handed_over_at
     and new.handed_over_at is not null
     and new.status <> 'disetujui' then
    raise exception 'Hanya klaim disetujui yang dapat diserahkan';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_claim_handover on public.claims;
create trigger guard_claim_handover
before update on public.claims
for each row execute procedure public.guard_claim_handover();

create or replace function public.sync_found_report_update()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  if new.type = 'temuan' then
    update public.items
    set title = new.item_title,
        category = new.category,
        location = new.location,
        found_at = new.incident_at,
        image_url = new.image_url,
        description = new.public_description,
        diterima_di_pos = new.diterima_di_pos,
        status = case
          when new.status = 'klaim' then 'Menunggu Verifikasi'
          when new.status = 'selesai' then 'Selesai'
          when new.diterima_di_pos = true then 'Ditemukan'
          else status
        end
    where source_report_id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists on_found_report_updated on public.reports;
create trigger on_found_report_updated
after update on public.reports
for each row execute procedure public.sync_found_report_update();

create or replace function public.handle_claim_updated()
returns trigger
language plpgsql
security definer set search_path = public
as $$
declare
  found_report_id uuid;
  next_item_status text;
  next_report_status public.report_status;
begin
  if new.status = old.status then
    return new;
  end if;

  -- A losing claim is closed by the admin action. The item and its report
  -- already belong to the winning claim, so this transition changes nothing.
  if new.status::text = 'ditutup' then
    return new;
  end if;

  select source_report_id
    into found_report_id
  from public.items
  where id = new.item_id;

  -- Update the report first so its sync trigger runs before the final item
  -- status is written below. Approval keeps the report in "klaim" until the
  -- handover action closes it, so "disetujui" never means "already picked up".
  if found_report_id is not null then
    next_report_status := case new.status
      when 'disetujui' then 'klaim'
      when 'ditolak' then 'ditemukan'
      else 'klaim'
    end;

    update public.reports
    set status = next_report_status
    where id = found_report_id;

    insert into public.report_events (report_id, title, description, created_by)
    values (
      found_report_id,
      case new.status
        when 'disetujui' then 'Klaim disetujui'
        when 'ditolak' then 'Klaim ditolak'
        else 'Klaim sedang ditinjau'
      end,
      case new.status
        when 'disetujui' then 'Klaim kepemilikan disetujui. Barang menunggu diambil pemilik pada jam kerja kantor.'
        when 'ditolak' then 'Klaim kepemilikan ditolak. Barang kembali tersedia di katalog.'
        else 'Petugas sedang memeriksa ciri kepemilikan.'
      end,
      new.user_id
    );
  end if;

  next_item_status := case new.status
    when 'diajukan' then 'Menunggu Verifikasi'
    when 'ditinjau' then 'Menunggu Verifikasi'
    when 'disetujui' then 'Klaim Disetujui'
    when 'ditolak' then 'Ditemukan'
  end;

  update public.items
  set status = next_item_status
  where id = new.item_id;

  return new;
end;
$$;

drop trigger if exists on_claim_updated on public.claims;
create trigger on_claim_updated
after update on public.claims
for each row execute procedure public.handle_claim_updated();

-- Timeline events come from the app paths (receipt, claim, handover), so a
-- generic status trigger is not created here. Drop it in case a previous run
-- left one behind.
drop trigger if exists on_report_status_changed on public.reports;

create or replace function public.remove_found_item_after_report_delete()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  delete from public.items where source_report_id = old.id;
  return old;
end;
$$;

drop trigger if exists on_found_report_deleted on public.reports;
create trigger on_found_report_deleted
after delete on public.reports
for each row execute procedure public.remove_found_item_after_report_delete();

-- Notifications
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  body text,
  type text check (type in ('report', 'claim', 'pickup', 'system')),
  link text,
  read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists idx_notifications_user_created on public.notifications(user_id, created_at desc);
create index if not exists idx_notifications_user_read on public.notifications(user_id, read);

alter table public.notifications enable row level security;

drop policy if exists "Users can view their notifications" on public.notifications;
drop policy if exists "Users can update their notifications" on public.notifications;

create policy "Users can view their notifications"
  on public.notifications for select using (auth.uid() = user_id);
create policy "Users can update their notifications"
  on public.notifications for update using (auth.uid() = user_id);

-- Notifications are written by the admin server actions (src/app/admin/actions.ts).
-- The old triggers wrote a second, differently worded notification for the same
-- transition, so they are dropped instead of recreated.
drop trigger if exists on_notify_report_status_changed on public.reports;
drop trigger if exists on_notify_claim_status_changed on public.claims;
drop function if exists public.notify_report_status_changed();
drop function if exists public.notify_claim_status_changed();

-- Finder-safe claim projection: a finder can read the status of the claim on
-- the item they handed in without seeing private answers or contact phone.
-- Dropped first because the return shape changed to include handed_over_at;
-- CREATE OR REPLACE cannot change an existing function's return type.
drop function if exists public.get_my_found_report_claim(uuid, text);
create or replace function public.get_my_found_report_claim(
  p_report_id uuid default null,
  p_ticket_code text default null
)
returns table (
  id uuid,
  item_id uuid,
  report_id uuid,
  status public.claim_status,
  ticket_code text,
  pickup_location text,
  pickup_at timestamptz,
  handed_over_at timestamptz,
  reviewed_at timestamptz,
  approved_at timestamptz,
  created_at timestamptz,
  updated_at timestamptz,
  is_claim_owner boolean
)
language sql
stable
security definer
set search_path = public
as $$
  select
    c.id,
    c.item_id,
    c.report_id,
    c.status,
    c.ticket_code,
    c.pickup_location,
    c.pickup_at,
    c.handed_over_at,
    c.reviewed_at,
    c.approved_at,
    c.created_at,
    c.updated_at,
    c.user_id = auth.uid() as is_claim_owner
  from public.claims c
  join public.items i on i.id = c.item_id
  join public.reports r on r.id = i.source_report_id
  where r.user_id = auth.uid()
    and (p_report_id is null or r.id = p_report_id)
    and (p_ticket_code is null or lower(c.ticket_code) = lower(p_ticket_code))
  order by (c.status = 'disetujui') desc, c.created_at desc
  limit 1;
$$;

revoke all on function public.get_my_found_report_claim(uuid, text) from public;
revoke all on function public.get_my_found_report_claim(uuid, text) from anon;
grant execute on function public.get_my_found_report_claim(uuid, text) to authenticated;