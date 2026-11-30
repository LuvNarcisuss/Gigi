-- Subscribers need to re-read their snapshot, without receiving the peer or preference data.
create table public.gigi_inbox_revisions (
    member uuid primary key references gigi.dancers(id) on delete cascade,
    revision bigint not null default 1
);
alter table public.gigi_inbox_revisions enable row level security;
revoke all on public.gigi_inbox_revisions from public, anon, authenticated;
grant select on public.gigi_inbox_revisions to authenticated;
create policy gigi_own_inbox_revision on public.gigi_inbox_revisions
    for select to authenticated using (member = (select auth.uid()) and (select gigi.member_active()));

create function gigi.notify_inbox_preference() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    if tg_op = 'UPDATE' and new is not distinct from old then return null; end if;
    insert into public.gigi_inbox_revisions as r (member) values (new.member)
    on conflict (member) do update set revision = r.revision + 1;
    return null;
end;
$$;
revoke all on function gigi.notify_inbox_preference() from public, anon, authenticated;
create trigger notify_inbox_preference after insert or update on gigi.thread_preferences
    for each row execute function gigi.notify_inbox_preference();
alter publication supabase_realtime add table public.gigi_inbox_revisions;
