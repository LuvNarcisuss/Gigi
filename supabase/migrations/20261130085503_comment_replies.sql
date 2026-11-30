-- Removing a comment keeps contributions by other authors. The read model only links visible parents.
alter table gigi.comments add column parent_id uuid references gigi.comments(id) on delete set null;
create index comments_parent on gigi.comments(parent_id) where parent_id is not null;

create or replace function gigi.community_snapshot() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare me uuid := auth.uid(); result jsonb;
begin
  if not gigi.member_active() then raise exception 'Sign in to continue.' using errcode='42501'; end if;
  with visible_works as materialized (select * from gigi.works w where gigi.work_visible(w)),
  visible_comments as materialized (
    select c.* from gigi.comments c join visible_works w on w.id=c.work
    where gigi.pair_visible(c.author) and not exists (
      select 1 from gigi.reports r where r.reporter=me and r.kind='comment' and r.target=c.id
    )
  ),
  work_counts as (
    select w.*, lr.likes, lr.saves, vw.views, lr.recent + vw.recent + cm.recent as recent
    from visible_works w
    cross join lateral (select count(*) filter(where kind='like') likes, count(*) filter(where kind='save') saves,
      count(*) filter(where created_at>=now()-interval '7 days') recent from gigi.reactions where work=w.id) lr
    cross join lateral (select count(*) views,count(*) filter(where day>=(now() at time zone 'UTC')::date-6) recent from gigi.views where work=w.id) vw
    cross join lateral (select count(*) recent from gigi.comments where work=w.id and created_at>=now()-interval '7 days') cm
  )
  select jsonb_build_object(
    'dancers',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',d.name,'handle',d.handle,'messageEligible',d.account_id is not null,'city',case when gigi.pair_visible(d.id) then d.city end,
      'bio',case when gigi.pair_visible(d.id) then d.bio else '' end,'avatar',case when gigi.pair_visible(d.id) then d.avatar end,'cover',case when gigi.pair_visible(d.id) then d.cover end) order by d.name,d.id)
      from gigi.dancers d where not d.deleting and (gigi.pair_visible(d.id) or exists(select 1 from gigi.blocks where member=me and peer=d.id))),'[]'),
    'works',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'authorID',w.author,'caption',w.caption,'style',w.style,'kind',w.kind,'media',w.media,'cover',w.cover,
      'duration',w.duration,'challengeID',w.challenge,'tutorial',w.tutorial,'status',w.status,'reason',case when w.author=me then w.reason end,'createdAt',w.created_at,
      'likes',w.likes,'saves',w.saves,'views',w.views,'recentEngagement',w.recent) order by w.created_at desc,w.id) from work_counts w),'[]'),
    'challenges',coalesce((select jsonb_agg(jsonb_build_object('id',id,'title',title,'prompt',prompt,'cover',cover,'deadline',deadline) order by starts_at desc)
      from gigi.challenges where starts_at<=now()),'[]'),
    'comments',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'workID',c.work,'authorID',c.author,
      'text',c.body,'createdAt',c.created_at,'parentID',parent.id) order by c.created_at,c.id)
      from visible_comments c left join visible_comments parent on parent.id=c.parent_id),'[]'),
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

alter function gigi.community_action(text,jsonb) rename to base_community_action;
revoke all on function gigi.base_community_action(text,jsonb) from public, anon, authenticated;

create function gigi.community_action(op text, f jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  me uuid := auth.uid();
  target_work uuid;
  target_comment uuid;
  target_author uuid;
  request_id uuid;
  message text;
begin
  if op not in ('comment','reply') then return gigi.base_community_action(op,f); end if;
  if not gigi.member_active() or jsonb_typeof(f) is distinct from 'object' then
    raise exception 'Sign in to continue.' using errcode='42501';
  end if;
  perform 1 from gigi.dancers where id=me and not deleting for no key update;
  if not found then raise exception 'This account is unavailable.'; end if;
  target_work := (f->>'id')::uuid;
  perform 1 from gigi.works w where w.id=target_work and w.status='approved' and gigi.work_visible(w) for share;
  if not found then raise exception 'This work is unavailable.'; end if;

  request_id := (f->>'requestID')::uuid;
  target_comment := (f->>'parentID')::uuid;
  message := btrim(f->>'text');
  if message is null or length(message) not between 1 and 2000 then
    raise exception 'Enter a comment of up to 2,000 characters.';
  end if;
  if op='reply' then
    if request_id is null then raise exception 'A reply request ID is required.'; end if;
    select c.author into target_author from gigi.comments c where c.id=target_comment and c.work=target_work;
    if not found then raise exception 'The original comment is unavailable.'; end if;
    perform pg_advisory_xact_lock(hashtextextended(least(me,target_author)::text||greatest(me,target_author)::text,0));
    perform 1 from gigi.comments c where c.id=target_comment and c.work=target_work and gigi.pair_visible(c.author)
      and not exists (select 1 from gigi.reports r where r.reporter=me and r.kind='comment' and r.target=c.id)
      for key share;
    if not found then raise exception 'The original comment is unavailable.'; end if;
  elsif target_comment is not null then
    raise exception 'Choose Reply to respond to this comment.';
  end if;
  request_id := coalesce(request_id,gen_random_uuid());
  insert into gigi.comments(id,author,work,body,parent_id) values(request_id,me,target_work,message,target_comment)
    on conflict(id) do nothing;
  if not found and not exists (
    select 1 from gigi.comments c where c.id=request_id and c.author=me and c.work=target_work
      and c.body=message and c.parent_id is not distinct from target_comment
  ) then raise exception 'This comment request has already been used.'; end if;
  return gigi.snapshot();
end $$;
revoke all on function gigi.community_action(text,jsonb) from public, anon, authenticated;
