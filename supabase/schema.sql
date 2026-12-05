-- Velia's Supabase schema. Run once in Dashboard > SQL Editor before deploying the app.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null default '',
  role text not null default 'family' check (role in ('family', 'adult', 'admin')),
  nombre text not null default '',
  telefono text not null default '',
  parentesco text not null default '',
  adult_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.adults (
  id uuid primary key default gen_random_uuid(),
  owner_uid uuid not null references public.profiles(id),
  adult_uid uuid not null references public.profiles(id),
  profile jsonb not null default '{}'::jsonb,
  status text not null default 'active' check (status in ('active', 'archived')),
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.profiles drop constraint if exists profiles_adult_id_fkey;
alter table public.profiles add constraint profiles_adult_id_fkey
  foreign key (adult_id) references public.adults(id) on delete set null;

create table if not exists public.adult_links (
  user_id uuid not null references public.profiles(id) on delete cascade,
  adult_id uuid not null references public.adults(id) on delete cascade,
  role text not null check (role in ('owner', 'viewer')),
  invite_id text,
  created_at timestamptz not null default now(),
  primary key (user_id, adult_id)
);

create table if not exists public.invitations (
  code text primary key,
  adult_id uuid not null references public.adults(id) on delete cascade,
  owner_uid uuid not null references public.profiles(id),
  expires_at timestamptz not null,
  redeemed_by uuid references public.profiles(id),
  redeemed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.adult_data (
  adult_id uuid not null references public.adults(id) on delete cascade,
  collection text not null,
  item_id text not null,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (adult_id, collection, item_id)
);
create index if not exists adult_data_collection_idx on public.adult_data(adult_id, collection);
create index if not exists adults_owner_idx on public.adults(owner_uid);
create index if not exists adult_links_user_idx on public.adult_links(user_id);

create or replace function public.is_velia_admin()
returns boolean language sql stable security definer set search_path = public
as $$ select exists(select 1 from public.profiles where id = auth.uid() and role = 'admin') $$;

create or replace function public.can_read_velia_adult(p_adult_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select auth.uid() is not null and exists (
    select 1 from public.adults a where a.id = p_adult_id and (
      a.owner_uid = auth.uid() or public.is_velia_admin() or
      (a.status <> 'archived' and (
        a.adult_uid = auth.uid() or exists (
          select 1 from public.adult_links l where l.adult_id = a.id and l.user_id = auth.uid()
        )
      ))
    )
  )
$$;

create or replace function public.velia_health_consent_is_valid(p_profile jsonb)
returns boolean language sql immutable
as $$
  select coalesce(p_profile #>> '{consentimientoDatosSalud,aceptado}', '') = 'true'
    and coalesce(p_profile #>> '{consentimientoDatosSalud,version}', '') = 'velia-privacidad-v1'
    and nullif(btrim(p_profile #>> '{consentimientoDatosSalud,firmante}'), '') is not null
    and nullif(p_profile #>> '{consentimientoDatosSalud,aceptadoPor}', '') is not null
    and nullif(p_profile #>> '{consentimientoDatosSalud,aceptadoEn}', '') is not null
$$;

create or replace function public.can_edit_velia_adult(p_adult_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select auth.uid() is not null and exists (
    select 1 from public.adults a where a.id = p_adult_id and
      (a.owner_uid = auth.uid() or public.is_velia_admin())
  )
$$;

create or replace function public.has_velia_health_consent(p_adult_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.adults a
    where a.id = p_adult_id
      and a.profile #>> '{consentimientoDatosSalud,aceptado}' = 'true'
      and a.profile #>> '{consentimientoDatosSalud,version}' = 'velia-privacidad-v1'
      and nullif(btrim(a.profile #>> '{consentimientoDatosSalud,firmante}'), '') is not null
      and nullif(a.profile #>> '{consentimientoDatosSalud,aceptadoPor}', '') is not null
      and nullif(a.profile #>> '{consentimientoDatosSalud,aceptadoEn}', '') is not null
  )
$$;

alter table public.profiles enable row level security;
alter table public.adults enable row level security;
alter table public.adult_links enable row level security;
alter table public.invitations enable row level security;
alter table public.adult_data enable row level security;

drop policy if exists profiles_select_self_or_admin on public.profiles;
create policy profiles_select_self_or_admin on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_velia_admin());
drop policy if exists profiles_insert_self_family on public.profiles;
create policy profiles_insert_self_family on public.profiles for insert to authenticated
  with check (id = auth.uid() and role = 'family');
drop policy if exists profiles_update_self_or_admin on public.profiles;
create policy profiles_update_self_or_admin on public.profiles for update to authenticated
  using (id = auth.uid() or public.is_velia_admin())
  with check ((id = auth.uid() and role = 'family') or public.is_velia_admin());

drop policy if exists adults_select_members on public.adults;
create policy adults_select_members on public.adults for select to authenticated
  using (public.can_read_velia_adult(id));
drop policy if exists adults_insert_owner on public.adults;
create policy adults_insert_owner on public.adults for insert to authenticated
  with check (
    owner_uid = auth.uid()
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('family', 'admin'))
    and public.velia_health_consent_is_valid(profile)
  );
drop policy if exists adults_update_owner_admin on public.adults;
create policy adults_update_owner_admin on public.adults for update to authenticated
  using (public.can_edit_velia_adult(id))
  with check (public.can_edit_velia_adult(id) and public.velia_health_consent_is_valid(profile));

drop policy if exists adult_links_read_members on public.adult_links;
create policy adult_links_read_members on public.adult_links for select to authenticated
  using (user_id = auth.uid() or public.can_edit_velia_adult(adult_id));
drop policy if exists adult_links_delete_owner on public.adult_links;
create policy adult_links_delete_owner on public.adult_links for delete to authenticated
  using (public.can_edit_velia_adult(adult_id));

drop policy if exists invitations_owner_manage on public.invitations;
drop policy if exists invitations_read_owner_admin on public.invitations;
drop policy if exists invitations_insert_adult_owner_admin on public.invitations;
drop policy if exists invitations_update_owner_admin on public.invitations;
drop policy if exists invitations_delete_owner_admin on public.invitations;
create policy invitations_read_owner_admin on public.invitations for select to authenticated
  using (owner_uid = auth.uid() or public.is_velia_admin());
create policy invitations_insert_adult_owner_admin on public.invitations for insert to authenticated
  with check (
    public.is_velia_admin()
    or (owner_uid = auth.uid() and public.can_edit_velia_adult(adult_id))
  );
create policy invitations_update_owner_admin on public.invitations for update to authenticated
  using (owner_uid = auth.uid() or public.is_velia_admin())
  with check (
    public.is_velia_admin()
    or (owner_uid = auth.uid() and public.can_edit_velia_adult(adult_id))
  );
create policy invitations_delete_owner_admin on public.invitations for delete to authenticated
  using (owner_uid = auth.uid() or public.is_velia_admin());

drop policy if exists adult_data_read_members on public.adult_data;
create policy adult_data_read_members on public.adult_data for select to authenticated
  using (
    (collection not in ('private', 'members') and public.can_read_velia_adult(adult_id))
    or public.can_edit_velia_adult(adult_id)
  );
drop policy if exists adult_data_write_owner_or_adult on public.adult_data;
drop policy if exists adult_data_insert_owner_or_adult on public.adult_data;
create policy adult_data_insert_owner_or_adult on public.adult_data for insert to authenticated
  with check (
    (public.can_edit_velia_adult(adult_id)
      and (collection not in ('routine', 'appointments', 'checkInSchedules', 'checkIns', 'checkInState', 'history')
        or public.has_velia_health_consent(adult_id)))
    or (collection in ('checkIns', 'checkInState', 'history', 'rewards', 'accessibility')
      and exists (select 1 from public.adults a where a.id = adult_id and a.adult_uid = auth.uid())
      and (collection not in ('checkIns', 'checkInState', 'history')
        or public.has_velia_health_consent(adult_id)))
  );
drop policy if exists adult_data_update_owner_or_adult on public.adult_data;
create policy adult_data_update_owner_or_adult on public.adult_data for update to authenticated
  using (
    public.can_edit_velia_adult(adult_id)
    or (collection in ('checkIns', 'checkInState', 'rewards', 'history', 'accessibility') and exists (
      select 1 from public.adults a where a.id = adult_id and a.adult_uid = auth.uid()
    ) and (collection not in ('checkIns', 'checkInState', 'history')
      or public.has_velia_health_consent(adult_id)))
  )
  with check (
    (public.can_edit_velia_adult(adult_id)
      and (collection not in ('routine', 'appointments', 'checkInSchedules', 'checkIns', 'checkInState', 'history')
        or public.has_velia_health_consent(adult_id)))
    or (collection in ('checkIns', 'checkInState', 'rewards', 'history', 'accessibility') and exists (
      select 1 from public.adults a where a.id = adult_id and a.adult_uid = auth.uid()
    ) and (collection not in ('checkIns', 'checkInState', 'history')
      or public.has_velia_health_consent(adult_id)))
  );
drop policy if exists adult_data_delete_owner_or_adult on public.adult_data;
create policy adult_data_delete_owner_or_adult on public.adult_data for delete to authenticated
  using (
    public.can_edit_velia_adult(adult_id)
    or (collection in ('checkIns', 'checkInState', 'rewards', 'history', 'accessibility')
      and exists (select 1 from public.adults a where a.id = adult_id and a.adult_uid = auth.uid()))
  );

grant select, insert, update on public.profiles to authenticated;
grant select, insert, update on public.adults to authenticated;
grant select, delete on public.adult_links to authenticated;
grant select, insert, update, delete on public.invitations to authenticated;
grant select, insert, update, delete on public.adult_data to authenticated;

create or replace function public.redeem_velia_invitation(p_code text)
returns uuid language plpgsql security definer set search_path = public
as $$
declare
  v_inv public.invitations%rowtype;
  v_profile public.profiles%rowtype;
begin
  if auth.uid() is null then raise exception 'Debes iniciar sesión.'; end if;
  select * into v_profile from public.profiles where id = auth.uid();
  if not found or v_profile.role <> 'family' then raise exception 'Inicia sesión con una cuenta familiar.'; end if;
  select * into v_inv from public.invitations where code = upper(trim(p_code)) for update;
  if not found or v_inv.redeemed_by is not null then raise exception 'El código ya se usó o no existe.'; end if;
  if v_inv.expires_at <= now() then raise exception 'El código venció.'; end if;
  update public.invitations set redeemed_by = auth.uid(), redeemed_at = now() where code = v_inv.code;
  insert into public.adult_links(user_id, adult_id, role, invite_id)
    values (auth.uid(), v_inv.adult_id, 'viewer', v_inv.code)
    on conflict (user_id, adult_id) do update set role = 'viewer', invite_id = excluded.invite_id;
  insert into public.adult_data(adult_id, collection, item_id, data)
    values (v_inv.adult_id, 'members', auth.uid()::text,
      jsonb_build_object('uid', auth.uid(), 'role', 'viewer', 'nombre', v_profile.nombre,
        'email', v_profile.email, 'inviteId', v_inv.code, 'createdAt', now()))
    on conflict (adult_id, collection, item_id) do update set data = excluded.data;
  return v_inv.adult_id;
end;
$$;

create or replace function public.register_velia_checkin(
  p_adult_id uuid, p_schedule_id text, p_date_key text, p_weekday integer, p_now timestamptz
) returns jsonb language plpgsql security invoker set search_path = public
as $$
declare
  v_checkin_id text := p_schedule_id || '_' || p_date_key;
  v_total integer;
  v_done integer;
  v_old jsonb;
  v_streak integer := 0;
  v_last text;
  v_increased boolean := false;
begin
  if not exists(select 1 from public.adults where id = p_adult_id and adult_uid = auth.uid()) then
    raise exception 'Solo el adulto puede confirmar su bienestar.';
  end if;
  insert into public.adult_data(adult_id, collection, item_id, data)
    values (p_adult_id, 'checkIns', v_checkin_id,
      jsonb_build_object('adultUid', auth.uid(), 'horarioId', p_schedule_id,
        'dateKey', p_date_key, 'createdAt', p_now, 'punctual', true))
    on conflict do nothing;
  if not found then raise exception 'Ya avisaste que estás bien en este horario.'; end if;

  select count(*) into v_total from public.adult_data
    where adult_id = p_adult_id and collection = 'checkInSchedules'
      and coalesce((data->>'activo')::boolean, true)
      and coalesce(data->'dias', '[1,2,3,4,5,6,7]'::jsonb) ? p_weekday::text;
  select count(*) into v_done from public.adult_data
    where adult_id = p_adult_id and collection = 'checkIns'
      and data->>'dateKey' = p_date_key;
  select data into v_old from public.adult_data
    where adult_id = p_adult_id and collection = 'checkInState' and item_id = 'progress';
  v_streak := coalesce((v_old->>'streak')::integer, 0);
  v_last := v_old->>'lastCompleteDate';
  if v_total > 0 and v_done >= v_total and v_last is distinct from p_date_key then
    v_streak := case when v_last = (p_date_key::date - 1)::text then v_streak + 1 else 1 end;
    v_increased := true;
    insert into public.adult_data(adult_id, collection, item_id, data)
      values (p_adult_id, 'checkInState', 'progress', jsonb_build_object(
        'streak', v_streak, 'lastCompleteDate', p_date_key, 'updatedAt', p_now))
      on conflict (adult_id, collection, item_id) do update set data = excluded.data, updated_at = now();
  end if;
  insert into public.adult_data(adult_id, collection, item_id, data)
    values (p_adult_id, 'history', gen_random_uuid()::text,
      jsonb_build_object('tipo', 'bienestar', 'detalle', 'Confirmación Estoy bien',
        'fecha', p_now, 'createdBy', auth.uid()));
  return jsonb_build_object('racha', v_streak, 'rachaAumento', v_increased);
end;
$$;

grant execute on function public.redeem_velia_invitation(text) to authenticated;
grant execute on function public.register_velia_checkin(uuid, text, text, integer, timestamptz) to authenticated;
