-- Each participant controls their own inbox without modifying the other participant's history.
create table gigi.thread_preferences (
  member uuid not null references gigi.dancers(id) on delete cascade,
  peer uuid not null references gigi.dancers(id) on delete cascade,
  pinned_at timestamptz,
  marked_unread boolean not null default false,
  hidden_through_at timestamptz,
  hidden_through_id uuid,
  primary key (member, peer),
  check (member <> peer),
  check ((hidden_through_at is null) = (hidden_through_id is null))
);
create index thread_preferences_peer on gigi.thread_preferences(peer);
alter table gigi.thread_preferences enable row level security;
revoke all on gigi.thread_preferences from public, anon, authenticated;

-- Callers select one side of a message using auth.uid() before applying the personal boundary.
create function gigi.inbox_message_visible(peer_id uuid, sent_at timestamptz, message_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
  select gigi.pair_visible(peer_id) and not exists (
    select 1 from gigi.thread_preferences p
    where p.member=(select auth.uid()) and p.peer=peer_id and
      (sent_at,message_id) <= (p.hidden_through_at,p.hidden_through_id)
  );
$$;
revoke all on function gigi.inbox_message_visible(uuid,timestamptz,uuid) from public, anon, authenticated;
grant execute on function gigi.inbox_message_visible(uuid,timestamptz,uuid) to authenticated;

alter policy gigi_message_participants on public.gigi_messages using (
  (select gigi.member_active()) and (
    (sender_id=(select auth.uid()) and gigi.inbox_message_visible(recipient_id,created_at,id)) or
    (recipient_id=(select auth.uid()) and gigi.inbox_message_visible(sender_id,created_at,id))
  )
);

create or replace function gigi.can_read_object(object_name text) returns boolean
language sql stable security definer set search_path='' as $$
  select gigi.member_active() and (
    split_part(object_name,'/',1)=(select auth.uid())::text or
    exists(select 1 from gigi.works w where ('storage:'||object_name) in (w.media,w.cover) and gigi.work_visible(w)) or
    exists(select 1 from gigi.dancers d where ('storage:'||object_name) in (d.avatar,d.cover) and gigi.pair_visible(d.id)) or
    exists(select 1 from public.gigi_messages m where m.media='storage:'||object_name and (
      (m.sender_id=(select auth.uid()) and gigi.inbox_message_visible(m.recipient_id,m.created_at,m.id)) or
      (m.recipient_id=(select auth.uid()) and gigi.inbox_message_visible(m.sender_id,m.created_at,m.id))
    ))
  );
$$;

create or replace function gigi.community_snapshot() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare me uuid := auth.uid(); result jsonb;
begin
  if not gigi.member_active() then raise exception 'Sign in to continue.' using errcode='42501'; end if;
  with visible_works as materialized (select * from gigi.works w where gigi.work_visible(w)),
  work_counts as (
    select w.*, lr.likes, lr.saves, vw.views, lr.recent + vw.recent + cm.recent as recent
    from visible_works w
    cross join lateral (select count(*) filter(where kind='like') likes, count(*) filter(where kind='save') saves,
      count(*) filter(where created_at>=now()-interval '7 days') recent from gigi.reactions where work=w.id) lr
    cross join lateral (select count(*) views,count(*) filter(where day>=(now() at time zone 'UTC')::date-6) recent from gigi.views where work=w.id) vw
    cross join lateral (select count(*) recent from gigi.comments where work=w.id and created_at>=now()-interval '7 days') cm
  )
  select jsonb_build_object(
    'dancers',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name,'handle',d.handle,'city',case when gigi.pair_visible(d.id) then d.city end,
      'bio',case when gigi.pair_visible(d.id) then d.bio else '' end,'avatar',case when gigi.pair_visible(d.id) then d.avatar end,'cover',case when gigi.pair_visible(d.id) then d.cover end) order by d.name,d.id)
      from gigi.dancers d where not d.deleting and (gigi.pair_visible(d.id) or exists(select 1 from gigi.blocks where member=me and peer=d.id))),'[]'),
    'works',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'authorID',w.author,'caption',w.caption,'style',w.style,'kind',w.kind,'media',w.media,'cover',w.cover,
      'duration',w.duration,'challengeID',w.challenge,'tutorial',w.tutorial,'status',w.status,'reason',case when w.author=me then w.reason end,'createdAt',w.created_at,
      'likes',w.likes,'saves',w.saves,'views',w.views,'recentEngagement',w.recent) order by w.created_at desc,w.id) from work_counts w),'[]'),
    'challenges',coalesce((select jsonb_agg(jsonb_build_object('id',id,'title',title,'prompt',prompt,'cover',cover,'deadline',deadline) order by starts_at desc)
      from gigi.challenges where starts_at<=now()),'[]'),
    'comments',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'workID',c.work,'authorID',c.author,'text',c.body,'createdAt',c.created_at) order by c.created_at,c.id)
      from gigi.comments c join visible_works w on c.work=w.id where gigi.pair_visible(c.author)
      and not exists(select 1 from gigi.reports where reporter=me and kind='comment' and target=c.id)),'[]'),
    'messages',coalesce((select jsonb_agg(jsonb_build_object('id',id,'senderID',sender_id,'recipientID',recipient_id,'kind',kind,'text',body,'media',media,'createdAt',created_at,'read',is_read) order by created_at,id)
      from public.gigi_messages where
        (sender_id=me and gigi.inbox_message_visible(recipient_id,created_at,id)) or
        (recipient_id=me and gigi.inbox_message_visible(sender_id,created_at,id))),'[]'),
    'threadPreferences',coalesce((select jsonb_agg(jsonb_build_object('peerID',p.peer,'pinnedAt',p.pinned_at,'markedUnread',p.marked_unread) order by p.peer)
      from gigi.thread_preferences p where p.member=me and (p.pinned_at is not null or p.marked_unread)
      and gigi.pair_visible(p.peer)), '[]'::jsonb),
    'following',coalesce((select jsonb_agg(peer) from gigi.follows where member=me and gigi.pair_visible(peer)),'[]'),
    'followers',coalesce((select jsonb_agg(member) from gigi.follows where peer=me and gigi.pair_visible(member)),'[]'),
    'blocked',coalesce((select jsonb_agg(peer) from gigi.blocks where member=me),'[]'),
    'liked',coalesce((select jsonb_agg(r.work) from gigi.reactions r join visible_works w on w.id=r.work where member=me and r.kind='like'),'[]'),
    'saved',coalesce((select jsonb_agg(r.work) from gigi.reactions r join visible_works w on w.id=r.work where member=me and r.kind='save'),'[]'),
    'giftReceipts',coalesce((select jsonb_agg(jsonb_build_object('id',l.reference,'workID',l.work,'senderID',l.member,
      'gift',l.gift,'quantity',l.quantity) order by l.created_at desc,l.reference)
      from gigi.ledger l join visible_works w on w.id=l.work
      where l.operation='gift' and (w.author=me or l.member=me) and gigi.pair_visible(l.member) and gigi.pair_visible(w.author)), '[]'),
    'balance',wa.balance,'checkInCount',wa.check_in_count,'lastCheckIn',wa.last_check_in,'postingUnlocked',wa.posting_unlocked
  ) into strict result from gigi.wallets wa where member=me;
  return result;
end $$;

-- Preserve the existing moderation, wallet, publishing and messaging dispatch.
alter function gigi.action(text,jsonb) rename to safety_action;
revoke all on function gigi.safety_action(text,jsonb) from public, anon, authenticated;
create function gigi.action(op text, f jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  me uuid := auth.uid();
  target uuid;
  boundary public.gigi_messages%rowtype;
  desired boolean;
begin
  if op not in ('pinChat','unreadChat','deleteChat','read') then
    return gigi.safety_action(op,f);
  end if;
  if not gigi.member_active() then raise exception 'Sign in to continue.' using errcode='42501'; end if;
  if jsonb_typeof(f) is distinct from 'object' or nullif(f->>'id','') is null then
    raise exception 'Choose a conversation to continue.';
  end if;
  perform 1 from gigi.dancers where id=me and not deleting for no key update;
  if not found then raise exception 'This account is unavailable.'; end if;
  if op <> 'read' or f->>'id' <> 'all' then
    target := (f->>'id')::uuid;
    if target=me or not gigi.pair_visible(target) then raise exception 'This conversation is unavailable.'; end if;
  end if;
  if op='read' then
    update gigi.thread_preferences set marked_unread=false
      where member=me and marked_unread and (target is null or peer=target) and gigi.pair_visible(peer);
    update public.gigi_messages set is_read=true where recipient_id=me and not is_read
      and (target is null or sender_id=target) and gigi.inbox_message_visible(sender_id,created_at,id);
    return gigi.snapshot();
  end if;

  if op='deleteChat' then
    select m.* into boundary from public.gigi_messages m where m.id=(f->>'through')::uuid
      and ((m.sender_id=me and m.recipient_id=target) or (m.recipient_id=me and m.sender_id=target));
    if not found then raise exception 'This conversation has changed. Please try again.'; end if;
    insert into gigi.thread_preferences as p(member,peer,hidden_through_at,hidden_through_id)
      values(me,target,boundary.created_at,boundary.id)
    on conflict(member,peer) do update set hidden_through_at=excluded.hidden_through_at,
      hidden_through_id=excluded.hidden_through_id, pinned_at=null, marked_unread=false
      where p.hidden_through_at is null or (p.hidden_through_at,p.hidden_through_id) <
        (excluded.hidden_through_at,excluded.hidden_through_id);
    return gigi.snapshot();
  end if;

  if not exists(select 1 from public.gigi_messages m
    where ((m.sender_id=me and m.recipient_id=target) or (m.recipient_id=me and m.sender_id=target))
      and gigi.inbox_message_visible(target,m.created_at,m.id)) then
    raise exception 'This conversation is unavailable.';
  end if;
  if op='pinChat' then
    desired := (f->>'enabled')::boolean;
    if desired is null then raise exception 'Choose whether to pin the conversation.'; end if;
    insert into gigi.thread_preferences as p(member,peer,pinned_at)
      values (me,target,case when desired then clock_timestamp() end)
    on conflict(member,peer) do update set
      pinned_at=case when desired then coalesce(p.pinned_at,excluded.pinned_at) end;
  else
    insert into gigi.thread_preferences(member,peer,marked_unread) values(me,target,true)
      on conflict(member,peer) do update set marked_unread=true;
  end if;
  return gigi.snapshot();
end;
$$;
revoke all on function gigi.action(text,jsonb) from public, anon, authenticated;
grant execute on function gigi.action(text,jsonb) to authenticated;
