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

create or replace function public.velia_health_consent_is_valid(p_profile jsonb)
returns boolean language sql immutable
as $$
  select coalesce(p_profile #>> '{consentimientoDatosSalud,aceptado}', '') = 'true'
    and coalesce(p_profile #>> '{consentimientoDatosSalud,version}', '') = 'velia-privacidad-v1'
    and nullif(btrim(p_profile #>> '{consentimientoDatosSalud,firmante}'), '') is not null
    and nullif(p_profile #>> '{consentimientoDatosSalud,aceptadoPor}', '') is not null
    and nullif(p_profile #>> '{consentimientoDatosSalud,aceptadoEn}', '') is not null
$$;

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
    or (collection in ('checkIns', 'checkInState', 'rewards', 'history', 'accessibility')
      and exists (select 1 from public.adults a where a.id = adult_id and a.adult_uid = auth.uid())
      and (collection not in ('checkIns', 'checkInState', 'history')
        or public.has_velia_health_consent(adult_id)))
  )
  with check (
    (public.can_edit_velia_adult(adult_id)
      and (collection not in ('routine', 'appointments', 'checkInSchedules', 'checkIns', 'checkInState', 'history')
        or public.has_velia_health_consent(adult_id)))
    or (collection in ('checkIns', 'checkInState', 'rewards', 'history', 'accessibility')
      and exists (select 1 from public.adults a where a.id = adult_id and a.adult_uid = auth.uid())
      and (collection not in ('checkIns', 'checkInState', 'history')
        or public.has_velia_health_consent(adult_id)))
  );

drop policy if exists adult_data_delete_owner_or_adult on public.adult_data;
create policy adult_data_delete_owner_or_adult on public.adult_data for delete to authenticated
  using (
    public.can_edit_velia_adult(adult_id)
    or (collection in ('checkIns', 'checkInState', 'rewards', 'history', 'accessibility')
      and exists (select 1 from public.adults a where a.id = adult_id and a.adult_uid = auth.uid()))
  );
