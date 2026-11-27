-- The authenticated member and the registration trigger share one atomic initializer.
create function gigi.provision_password_member(member_id uuid, accepted_revision text)
returns void language plpgsql security invoker set search_path = '' as $$
begin
  insert into gigi.dancers(id, account_id, name, handle, agreement_revision, consent_at)
  values (member_id, member_id, 'Dancer', 'dancer_' || replace(member_id::text, '-', ''), accepted_revision, now())
  on conflict (id) do nothing;
  if found then
    insert into gigi.wallets(member) values (member_id);
  end if;
end;
$$;
revoke all on function gigi.provision_password_member(uuid,text) from public, anon, authenticated;

create or replace function gigi.create_dancer() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.email is not null and new.raw_user_meta_data->'consent' = 'true'::jsonb
     and new.raw_user_meta_data->>'agreement_revision' = '2026-11-27' then
    perform gigi.provision_password_member(new.id, '2026-11-27');
    return new;
  end if;

  -- Studio confirms a password identity after inserting it, within the same Auth transaction.
  if not (coalesce(new.raw_user_meta_data, '{}'::jsonb) ?| array['consent','agreement_revision'])
     and exists (select 1 from auth.users u where u.id = new.id and u.email is not null
                 and u.email_confirmed_at is not null and coalesce(u.encrypted_password, '') <> '') then
    return new;
  end if;
  raise exception 'Please accept the Terms of Use and Privacy Policy.';
end;
$$;

drop trigger gigi_create_dancer on auth.users;
create constraint trigger gigi_create_dancer after insert on auth.users
  deferrable initially deferred for each row execute function gigi.create_dancer();

create function gigi.accept_agreement(accepted_revision text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  member_id uuid := auth.uid();
begin
  if accepted_revision is distinct from '2026-11-27' then
    raise exception 'Please review the current Gigi agreements.' using errcode = '22023';
  end if;
  if gigi.member_active() then return; end if;
  if not exists (select 1 from auth.users u where u.id = member_id and u.email is not null
                 and u.email_confirmed_at is not null and coalesce(u.encrypted_password, '') <> ''
                 and (u.banned_until is null or u.banned_until <= now())) then
    raise exception 'Sign in to continue.' using errcode = '42501';
  end if;
  perform gigi.provision_password_member(member_id, accepted_revision);
  if not gigi.member_active() then
    raise exception 'Sign in to continue.' using errcode = '42501';
  end if;
end;
$$;

create function public.gigi_accept_agreement(accepted_revision text) returns void
language sql security invoker set search_path = '' as $$ select gigi.accept_agreement(accepted_revision) $$;
revoke all on function gigi.accept_agreement(text), public.gigi_accept_agreement(text) from public, anon, authenticated;
grant execute on function gigi.accept_agreement(text), public.gigi_accept_agreement(text) to authenticated;
