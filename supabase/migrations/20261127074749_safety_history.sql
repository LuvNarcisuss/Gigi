-- Active rows drive visibility. The member's private history retains the context of each decision.
create table gigi.safety_events (
  id bigint generated always as identity primary key,
  actor uuid not null references gigi.dancers(id) on delete cascade,
  action text not null check (action in ('report','withdrawReport','block','unblock')),
  kind text not null check (kind in ('work','comment','account')),
  target uuid not null,
  title text not null,
  author_id uuid,
  reason text,
  created_at timestamptz not null default now()
);
alter table gigi.safety_events enable row level security;
revoke all on gigi.safety_events from public, anon, authenticated;
create index safety_events_actor_target on gigi.safety_events(actor, kind, target, id desc);

create function gigi.safety_context(k text, t uuid)
returns table(label text, author uuid) language sql stable set search_path='' as $$
  select coalesce(nullif(w.caption,''),initcap(w.kind)), w.author from gigi.works w where k='work' and w.id=t
  union all select c.body,c.author from gigi.comments c where k='comment' and c.id=t
  union all select d.name || ' (@' || ltrim(d.handle,'@') || ')',d.id from gigi.dancers d where k='account' and d.id=t
$$;
revoke all on function gigi.safety_context(text,uuid) from public,anon,authenticated;

insert into gigi.safety_events(actor,action,kind,target,title,author_id,reason,created_at)
select r.reporter,'report',r.kind,r.target,coalesce(c.label,initcap(r.kind)),c.author,r.reason,r.created_at
from gigi.reports r left join lateral gigi.safety_context(r.kind,r.target) c on true;

insert into gigi.safety_events(actor,action,kind,target,title,author_id)
select b.member,'block','account',b.peer,c.label,c.author from gigi.blocks b
cross join lateral gigi.safety_context('account',b.peer) c;

create function gigi.record_safety_event() returns trigger
language plpgsql security definer set search_path='' as $$
declare a uuid; t uuid; k text; event text; why text; label text; author uuid;
begin
  if tg_table_name='reports' then
    if tg_op='INSERT' then a:=new.reporter; k:=new.kind; t:=new.target; why:=new.reason; event:='report';
    else a:=old.reporter; k:=old.kind; t:=old.target; why:=old.reason; event:='withdrawReport'; end if;
  else
    k:='account';
    if tg_op='INSERT' then a:=new.member; t:=new.peer; event:='block';
    else a:=old.member; t:=old.peer; event:='unblock'; end if;
  end if;
  -- Cascading account cleanup is not a voluntary undo.
  if tg_op='DELETE' and a is distinct from auth.uid() then return null; end if;
  if not exists(select 1 from gigi.dancers where id=a and not deleting) then return null; end if;
  select c.label,c.author into label,author from gigi.safety_context(k,t) c;
  insert into gigi.safety_events(actor,action,kind,target,title,author_id,reason)
    values(a,event,k,t,coalesce(label,initcap(k)),author,why);
  return null;
end $$;
revoke all on function gigi.record_safety_event() from public,anon,authenticated;
create trigger record_report after insert or delete on gigi.reports for each row execute function gigi.record_safety_event();
create trigger record_block after insert or delete on gigi.blocks for each row execute function gigi.record_safety_event();

alter function gigi.snapshot() rename to community_snapshot;
revoke all on function gigi.community_snapshot() from public,anon,authenticated;
create function gigi.snapshot() returns jsonb language sql stable security definer set search_path='' as $$
  select gigi.community_snapshot() || jsonb_build_object('reports',coalesce((
    select jsonb_agg(jsonb_build_object('target',r.target,'kind',r.kind,'title',coalesce(e.title,initcap(r.kind)),
      'reason',r.reason) order by r.created_at desc,r.target)
    from (select distinct on (kind,target) kind,target,reason,created_at from gigi.reports
          where reporter=(select auth.uid()) order by kind,target,created_at desc,id desc) r
    left join lateral (select title from gigi.safety_events where actor=(select auth.uid())
      and kind=r.kind and target=r.target and action='report' order by id desc limit 1) e on true
  ),'[]'::jsonb))
$$;
alter function gigi.action(text,jsonb) rename to community_action;
revoke all on function gigi.community_action(text,jsonb) from public,anon,authenticated;
create function gigi.action(op text, f jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); t uuid; k text;
begin
  if op not in ('report','withdrawReport','block') then return gigi.community_action(op,f); end if;
  if not gigi.member_active() then raise exception 'Sign in to continue.' using errcode='42501'; end if;
  perform 1 from gigi.dancers where id=me and not deleting for no key update;
  if not found then raise exception 'This account is unavailable.'; end if;
  t:=(f->>'id')::uuid;
  k:=f->>'kind';
  if op='withdrawReport' then
    delete from gigi.reports where reporter=me and kind=k and target=t;
    return gigi.snapshot();
  end if;
  if op='report' and exists(select 1 from gigi.reports where reporter=me and kind=k and target=t and reason=f->>'reason') then
    return gigi.snapshot();
  end if;
  if op='block' then
    perform pg_advisory_xact_lock(hashtextextended(least(me,t)::text||greatest(me,t)::text,0));
    if exists(select 1 from gigi.blocks where member=me and peer=t) then return gigi.snapshot(); end if;
    if not gigi.pair_visible(t) then raise exception 'This dancer is unavailable.'; end if;
  end if;
  return gigi.community_action(op,f);
end $$;
revoke all on function gigi.snapshot(),gigi.action(text,jsonb) from public,anon,authenticated;
grant execute on function gigi.snapshot(),gigi.action(text,jsonb) to authenticated;
