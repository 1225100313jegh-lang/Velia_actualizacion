-- Routine and appointment records remain restricted to the adult's owner or an
-- administrator, but do not require the separate health-consent record.
-- Check-in schedules, check-ins, and check-in state continue to require consent.

drop policy if exists adult_data_insert_owner_or_adult on public.adult_data;
create policy adult_data_insert_owner_or_adult on public.adult_data for insert to authenticated
  with check (
    (public.can_edit_velia_adult(adult_id)
      and (collection not in ('checkInSchedules', 'checkIns', 'checkInState')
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
      and (collection not in ('checkInSchedules', 'checkIns', 'checkInState')
        or public.has_velia_health_consent(adult_id)))
    or (collection in ('checkIns', 'checkInState', 'rewards', 'history', 'accessibility') and exists (
      select 1 from public.adults a where a.id = adult_id and a.adult_uid = auth.uid()
    ) and (collection not in ('checkIns', 'checkInState', 'history')
      or public.has_velia_health_consent(adult_id)))
  );
