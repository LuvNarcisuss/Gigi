create or replace function gigi.pair_visible(peer_id uuid) returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from gigi.dancers where id=peer_id and not deleting)
     and not exists(select 1 from gigi.reports where reporter=(select auth.uid()) and kind='account' and target=peer_id)
     and not exists(select 1 from gigi.blocks where
       (member=(select auth.uid()) and peer=peer_id) or (member=peer_id and peer=(select auth.uid())));
$$;

create or replace function gigi.work_visible(w gigi.works) returns boolean language sql stable set search_path='' as $$
  select w.status<>'removed'
    and not exists(select 1 from gigi.reports where reporter=(select auth.uid()) and kind='work' and target=w.id)
    and (w.author=(select auth.uid()) or (w.status='approved' and gigi.pair_visible(w.author)));
$$;

create or replace function gigi.snapshot() returns jsonb language plpgsql stable security definer set search_path='' as $$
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
      from public.gigi_messages where (sender_id=me and gigi.pair_visible(recipient_id)) or (recipient_id=me and gigi.pair_visible(sender_id))),'[]'),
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
