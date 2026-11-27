create schema gigi;
revoke all on schema gigi from public, anon, authenticated;
alter default privileges in schema gigi revoke execute on functions from public;

create table gigi.dancers (
  id uuid primary key,
  account_id uuid unique references auth.users(id) on delete cascade,
  name text not null check (length(name) between 1 and 48),
  handle text not null unique,
  city text check (length(city) <= 80),
  bio text not null default '' check (length(bio) <= 280),
  avatar text,
  cover text,
  agreement_revision text,
  consent_at timestamptz,
  deleting boolean not null default false,
  check (account_id is null or (account_id = id and consent_at is not null))
);

create table gigi.wallets (
  member uuid primary key references gigi.dancers on delete cascade,
  balance bigint not null default 0 check (balance >= 0),
  posting_unlocked boolean not null default false,
  check_in_count integer not null default 0,
  last_check_in date
);

create function gigi.create_dancer() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.email is null or new.raw_user_meta_data->'consent' is distinct from 'true'::jsonb
     or new.raw_user_meta_data->>'agreement_revision' is distinct from '2026-11-27' then
    raise exception 'Please accept the Terms of Use and Privacy Policy.';
  end if;
  insert into gigi.dancers(id, account_id, name, handle, agreement_revision, consent_at)
  values(new.id, new.id, 'Dancer', 'dancer_' || replace(new.id::text, '-', ''),
         '2026-11-27', now());
  insert into gigi.wallets(member) values(new.id);
  return new;
end $$;
create trigger gigi_create_dancer after insert on auth.users for each row execute function gigi.create_dancer();

create table gigi.challenges (
  id uuid primary key,
  title text not null,
  prompt text not null,
  cover text,
  starts_at timestamptz not null,
  deadline timestamptz not null check (deadline > starts_at)
);
create table gigi.works (
  id uuid primary key,
  author uuid not null references gigi.dancers on delete cascade,
  caption text not null check (length(caption) between 1 and 50),
  style text not null check (length(style) between 1 and 60),
  kind text not null check (kind in ('video','photo')),
  media text not null,
  cover text not null,
  duration numeric not null check ((kind='photo' and duration=0) or (kind='video' and duration>0 and duration<=60)),
  challenge uuid references gigi.challenges,
  tutorial boolean not null default false,
  status text not null default 'pending' check (status in ('pending','approved','rejected','removed')),
  reason text,
  created_at timestamptz not null default now()
);
create index works_author on gigi.works(author);
create index works_challenge on gigi.works(challenge);
create index works_media on gigi.works(media);
create index works_cover on gigi.works(cover);

create table gigi.follows (
  member uuid references gigi.dancers on delete cascade,
  peer uuid references gigi.dancers on delete cascade,
  primary key(member,peer), check(member <> peer)
);
create index follows_peer on gigi.follows(peer);
create table gigi.blocks (
  member uuid references gigi.dancers on delete cascade,
  peer uuid references gigi.dancers on delete cascade,
  primary key(member,peer), check(member <> peer)
);
create index blocks_peer on gigi.blocks(peer);
create table gigi.reactions (
  member uuid references gigi.dancers on delete cascade,
  work uuid references gigi.works on delete cascade,
  kind text check(kind in ('like','save')),
  created_at timestamptz not null default now(),
  primary key(member,work,kind)
);
create index reactions_work on gigi.reactions(work,kind,created_at);
create table gigi.views (
  member uuid references gigi.dancers on delete cascade,
  work uuid references gigi.works on delete cascade,
  day date not null default (now() at time zone 'UTC')::date,
  primary key(member,work,day)
);
create index views_work on gigi.views(work,day);
create table gigi.comments (
  id uuid primary key default gen_random_uuid(),
  author uuid not null references gigi.dancers on delete cascade,
  work uuid not null references gigi.works on delete cascade,
  body text not null check(length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index comments_work on gigi.comments(work,created_at);
create index comments_author on gigi.comments(author);
create table public.gigi_messages (
  id uuid primary key,
  sender_id uuid not null references gigi.dancers on delete cascade,
  recipient_id uuid not null references gigi.dancers on delete cascade,
  kind text not null check (kind in ('text','image','voice')),
  body text not null default '' check(length(body)<=4000),
  media text,
  created_at timestamptz not null default now(),
  is_read boolean not null default false,
  check(sender_id<>recipient_id),
  check((kind='text' and length(body)>0 and media is null) or (kind<>'text' and media is not null))
);
create index messages_sender on public.gigi_messages(sender_id,created_at);
create index messages_recipient on public.gigi_messages(recipient_id,created_at);
create index messages_media on public.gigi_messages(media) where media is not null;
revoke all on public.gigi_messages from public, anon, authenticated;
grant select on public.gigi_messages to authenticated;
alter table public.gigi_messages enable row level security;
alter publication supabase_realtime add table public.gigi_messages;

create table gigi.reports (
  id uuid primary key default gen_random_uuid(),
  reporter uuid not null references gigi.dancers on delete cascade,
  kind text not null check(kind in ('account','work','comment')),
  target uuid not null,
  reason text not null check(reason in ('Sexual Content','Abusive Language','Religious Discrimination','Incorrect Content','Gender Discrimination')),
  created_at timestamptz not null default now(),
  unique(reporter,kind,target,reason)
);
create table gigi.ledger (
  member uuid references gigi.dancers on delete cascade,
  operation text check(operation in ('checkIn','publish','gift')),
  reference text,
  delta integer not null check(delta<>0),
  work uuid,
  gift integer,
  quantity integer,
  created_at timestamptz not null default now(),
  primary key(member,operation,reference)
);

do $$ declare tbl record; begin
  for tbl in select tablename from pg_tables where schemaname='gigi' loop
    execute format('alter table gigi.%I enable row level security',tbl.tablename);
  end loop;
end $$;

create function gigi.member_active() returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from gigi.dancers where account_id=(select auth.uid()) and not deleting);
$$;
create function gigi.pair_visible(peer_id uuid) returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from gigi.dancers where id=peer_id and not deleting)
     and not exists(select 1 from gigi.blocks where
       (member=(select auth.uid()) and peer=peer_id) or (member=peer_id and peer=(select auth.uid())));
$$;
create policy gigi_message_participants on public.gigi_messages for select to authenticated using (
  (select gigi.member_active()) and (
    (sender_id=(select auth.uid()) and gigi.pair_visible(recipient_id)) or
    (recipient_id=(select auth.uid()) and gigi.pair_visible(sender_id))
  )
);

create function gigi.work_visible(w gigi.works) returns boolean language sql stable set search_path='' as $$
  select w.status<>'removed' and (w.author=(select auth.uid()) or (w.status='approved' and gigi.pair_visible(w.author)));
$$;
create function gigi.can_read_object(object_name text) returns boolean language sql stable security definer set search_path='' as $$
  select gigi.member_active() and (
    split_part(object_name,'/',1)=(select auth.uid())::text or
    exists(select 1 from gigi.works w where ('storage:'||object_name) in (w.media,w.cover) and gigi.work_visible(w)) or
    exists(select 1 from gigi.dancers d where ('storage:'||object_name) in (d.avatar,d.cover) and gigi.pair_visible(d.id)) or
    exists(select 1 from public.gigi_messages m where m.media='storage:'||object_name
      and ((m.sender_id=(select auth.uid()) and gigi.pair_visible(m.recipient_id))
        or (m.recipient_id=(select auth.uid()) and gigi.pair_visible(m.sender_id))))
  );
$$;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('gigi-media','gigi-media',false,52428800,
  array['image/jpeg','image/png','image/heic','image/heif','video/mp4','video/quicktime','audio/mp4','audio/x-m4a','audio/m4a','audio/aac']);
create policy gigi_insert_media on storage.objects for insert to authenticated with check (
  bucket_id='gigi-media' and (select gigi.member_active()) and
  split_part(name,'/',1)=(select auth.uid())::text and
  name ~* '^[0-9a-f-]{36}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|heic|heif|mp4|mov|m4a|aac)$'
);
create policy gigi_read_media on storage.objects for select to authenticated using
  (bucket_id='gigi-media' and gigi.can_read_object(name));

create function gigi.owned_media(ref text, category text) returns text language plpgsql stable security definer set search_path='' as $$
declare path text;
begin
  if ref is null or not starts_with(ref,'storage:'||auth.uid()::text||'/') then
    raise exception 'Upload the file before continuing.';
  end if;
  path := substr(ref,9);
  if not exists (select 1 from storage.objects where bucket_id='gigi-media' and name=path
    and case category when 'image' then metadata->>'mimetype' in ('image/jpeg','image/png','image/heic','image/heif')
      when 'video' then metadata->>'mimetype' in ('video/mp4','video/quicktime')
      when 'voice' then metadata->>'mimetype' in ('audio/mp4','audio/x-m4a','audio/m4a','audio/aac')
      else false end) then raise exception 'The uploaded file is unavailable or has the wrong format.'; end if;
  return ref;
end $$;

create function gigi.snapshot() returns jsonb language plpgsql stable security definer set search_path='' as $$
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
      from gigi.comments c join visible_works w on c.work=w.id where gigi.pair_visible(c.author)),'[]'),
    'messages',coalesce((select jsonb_agg(jsonb_build_object('id',id,'senderID',sender_id,'recipientID',recipient_id,'kind',kind,'text',body,'media',media,'createdAt',created_at,'read',is_read) order by created_at,id)
      from public.gigi_messages where (sender_id=me and gigi.pair_visible(recipient_id)) or (recipient_id=me and gigi.pair_visible(sender_id))),'[]'),
    'following',coalesce((select jsonb_agg(peer) from gigi.follows where member=me and gigi.pair_visible(peer)),'[]'),
    'followers',coalesce((select jsonb_agg(member) from gigi.follows where peer=me and gigi.pair_visible(member)),'[]'),
    'blocked',coalesce((select jsonb_agg(peer) from gigi.blocks where member=me),'[]'),
    'liked',coalesce((select jsonb_agg(r.work) from gigi.reactions r join visible_works w on w.id=r.work where member=me and r.kind='like'),'[]'),
    'saved',coalesce((select jsonb_agg(r.work) from gigi.reactions r join visible_works w on w.id=r.work where member=me and r.kind='save'),'[]'),
    'balance',wa.balance,'checkInCount',wa.check_in_count,'lastCheckIn',wa.last_check_in,'postingUnlocked',wa.posting_unlocked
  ) into strict result from gigi.wallets wa where member=me;
  return result;
end $$;

create function gigi.publish_work(me uuid, target uuid, f jsonb) returns void language plpgsql set search_path='' as $$
declare
  previous gigi.works%rowtype;
  category text := f->>'kind';
  attachment text;
  poster text;
  challenge_id uuid := nullif(f->>'challengeID','')::uuid;
  duration_seconds numeric := (f->>'duration')::numeric;
  caption_text text := btrim(f->>'caption');
  style_text text := btrim(f->>'style');
begin
  select * into previous from gigi.works where id=target for update;
  if found then
    if previous.author<>me or previous.status='removed' then raise exception 'This work is unavailable.'; end if;
    if previous.status in ('pending','approved') then
      if (previous.caption,previous.style,previous.kind,previous.media,previous.cover,previous.duration,previous.challenge)
        is distinct from (caption_text,style_text,category,f->>'media',f->>'cover',duration_seconds,challenge_id) then
        raise exception 'This submission already exists.';
      end if;
      return;
    end if;
  end if;
  if challenge_id is not null and (category is distinct from 'video' or not exists(
    select 1 from gigi.challenges where id=challenge_id and starts_at<=clock_timestamp() and deadline>clock_timestamp())) then
    raise exception 'This challenge is closed. Remove it to publish a regular clip.';
  end if;
  attachment := gigi.owned_media(f->>'media',case category when 'photo' then 'image' when 'video' then 'video' end);
  poster := gigi.owned_media(f->>'cover','image');
  if not (select posting_unlocked from gigi.wallets where member=me) then
    update gigi.wallets set balance=balance-10,posting_unlocked=true where member=me and balance>=10;
    if not found then raise exception 'You need 10 Coins to unlock posting.'; end if;
    insert into gigi.ledger(member,operation,reference,delta,work) values(me,'publish',target::text,-10,target);
  end if;
  insert into gigi.works(id,author,caption,style,kind,media,cover,duration,challenge)
  values(target,me,caption_text,style_text,category,attachment,poster,duration_seconds,challenge_id)
  on conflict(id) do update set caption=excluded.caption,style=excluded.style,kind=excluded.kind,media=excluded.media,
    cover=excluded.cover,duration=excluded.duration,challenge=excluded.challenge,status='pending',reason=null,created_at=now()
    where gigi.works.author=me and gigi.works.status='rejected';
  if not found then raise exception 'This submission already exists.'; end if;
end $$;

create function gigi.spend_gift(me uuid,target uuid,f jsonb) returns void language plpgsql set search_path='' as $$
declare
  request_id uuid := (f->>'requestID')::uuid;
  gift_index integer := (f->>'gift')::integer;
  units integer := (f->>'quantity')::integer;
  cost integer;
  existing gigi.ledger%rowtype;
begin
  if request_id is null or gift_index is null or gift_index not between 0 and 7 or units is null or units not between 1 and 999 then
    raise exception 'Choose a gift and quantity.';
  end if;
  select * into existing from gigi.ledger where member=me and operation='gift' and reference=request_id::text;
  if found then
    if (existing.work,existing.gift,existing.quantity) is distinct from (target,gift_index,units) then raise exception 'This gift request has already been used.'; end if;
    return;
  end if;
  if not exists(select 1 from gigi.works w where id=target and author<>me and status='approved' and gigi.work_visible(w)) then
    raise exception 'This work cannot receive a gift.';
  end if;
  cost := units * case when gift_index<4 then 50 else 100 end;
  update gigi.wallets set balance=balance-cost where member=me and balance>=cost;
  if not found then raise exception 'You need more Coins for this gift.'; end if;
  insert into gigi.ledger(member,operation,reference,delta,work,gift,quantity) values(me,'gift',request_id::text,-cost,target,gift_index,units);
end $$;

create function gigi.action(op text, f jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  me uuid := auth.uid();
  target uuid;
  peer_id uuid;
  work_row gigi.works%rowtype;
  incoming public.gigi_messages%rowtype;
  prior public.gigi_messages%rowtype;
  today date := (now() at time zone 'UTC')::date;
  claim_count integer;
  change_id uuid;
  desired boolean := case when f ? 'enabled' then (f->>'enabled')::boolean end;
begin
  if jsonb_typeof(f) is distinct from 'object' or not gigi.member_active() then raise exception 'Sign in to continue.' using errcode='42501'; end if;
  -- Serialize a member's writes, including retries, before reading their wallet or changing their account.
  perform 1 from gigi.dancers where id=me and not deleting for no key update;
  if not found then raise exception 'This account is unavailable.'; end if;
  if op='purchase' then raise exception 'Coin purchases are unavailable.'; end if;
  if op not in ('checkIn','profile') and not (op='read' and f->>'id'='all') then
    target := (f->>'id')::uuid;
    if target is null then raise exception 'Choose an item to continue.'; end if;
  end if;
  -- A block and a follow or message from the opposite side must have a deterministic order.
  if op in ('follow','block','unblock','message') then
    peer_id := case when op='message' then (f->>'recipientID')::uuid else target end;
    if peer_id is null or me=peer_id or not exists(select 1 from gigi.dancers where id=peer_id and not deleting) then raise exception 'This dancer is unavailable.'; end if;
    perform pg_advisory_xact_lock(hashtextextended(least(me,peer_id)::text||greatest(me,peer_id)::text,0));
  end if;
  if op in ('like','save','view','comment') then
    select * into work_row from gigi.works w where w.id=target and w.status='approved' and gigi.work_visible(w) for share;
    if not found then raise exception 'This work is unavailable.'; end if;
  end if;
  case op
  when 'publish' then perform gigi.publish_work(me,target,f);
  when 'gift' then perform gigi.spend_gift(me,target,f);
  when 'checkIn' then
    update gigi.wallets set check_in_count=check_in_count+1,last_check_in=today,balance=balance+(check_in_count%8+1)*10
      where member=me and last_check_in is distinct from today returning check_in_count into claim_count;
    if found then
      insert into gigi.ledger(member,operation,reference,delta) values(me,op,today::text,((claim_count-1)%8+1)*10);
    end if;
  when 'profile' then
    update gigi.dancers set name=btrim(f->>'name'),bio=btrim(coalesce(f->>'bio','')),
      city=case when f ? 'city' then nullif(btrim(f->>'city'),'') else city end,
      avatar=case when f ? 'avatar' then case when nullif(f->>'avatar','') is not null then gigi.owned_media(f->>'avatar','image') end else avatar end,
      cover=case when f ? 'cover' then case when nullif(f->>'cover','') is not null then gigi.owned_media(f->>'cover','image') end else cover end
    where id=me;
  when 'follow' then
    if not gigi.pair_visible(peer_id) then raise exception 'Following is unavailable.'; end if;
    if coalesce(desired,not exists(select 1 from gigi.follows where member=me and peer=peer_id)) then
      insert into gigi.follows values(me,peer_id) on conflict do nothing;
    else delete from gigi.follows where member=me and peer=peer_id; end if;
  when 'block' then
    insert into gigi.blocks values(me,peer_id) on conflict do nothing;
    delete from gigi.follows where (member=me and peer=peer_id) or (member=peer_id and peer=me);
  when 'unblock' then delete from gigi.blocks where member=me and peer=peer_id;
  when 'like','save' then
    if coalesce(desired,not exists(select 1 from gigi.reactions where member=me and work=target and kind=op)) then
      insert into gigi.reactions(member,work,kind) values(me,target,op) on conflict do nothing;
    else delete from gigi.reactions where member=me and work=target and kind=op; end if;
  when 'view' then insert into gigi.views(member,work) values(me,target) on conflict do nothing;
  when 'comment' then
    change_id := coalesce((f->>'requestID')::uuid,gen_random_uuid());
    insert into gigi.comments(id,author,work,body) values(change_id,me,target,btrim(f->>'text')) on conflict do nothing;
    if not found and not exists(select 1 from gigi.comments where id=change_id and author=me and work=target and body=btrim(f->>'text')) then
      raise exception 'This comment request has already been used.';
    end if;
  when 'removeComment' then
    delete from gigi.comments where id=target and author=me;
    if not found then raise exception 'This comment is unavailable.'; end if;
  when 'removeWork' then
    update gigi.works set status='removed',reason=null where id=target and author=me;
    if not found then raise exception 'This work is unavailable.'; end if;
  when 'report' then
    if not (case f->>'kind'
      when 'account' then target<>me and gigi.pair_visible(target)
      when 'work' then exists(select 1 from gigi.works w where id=target and author<>me and gigi.work_visible(w))
      when 'comment' then exists(select 1 from gigi.comments c join gigi.works w on c.work=w.id where c.id=target and c.author<>me and gigi.pair_visible(c.author) and gigi.work_visible(w))
      else false end) then raise exception 'This item cannot be reported.'; end if;
    insert into gigi.reports(reporter,kind,target,reason) values(me,f->>'kind',target,f->>'reason') on conflict do nothing;
  when 'message' then
    if not gigi.pair_visible(peer_id) or not exists(select 1 from gigi.dancers where id=peer_id and account_id is not null) then raise exception 'Messaging is unavailable for this dancer.'; end if;
    incoming.kind := f->>'kind';
    incoming.body := btrim(coalesce(f->>'text',''));
    incoming.media := case when incoming.kind in ('image','voice') then gigi.owned_media(f->>'media',incoming.kind) end;
    insert into public.gigi_messages(id,sender_id,recipient_id,kind,body,media) values(target,me,peer_id,incoming.kind,incoming.body,incoming.media) on conflict(id) do nothing;
    if not found then
      select * into prior from public.gigi_messages where id=target;
      if (prior.sender_id,prior.recipient_id,prior.kind,prior.body,prior.media) is distinct from (me,peer_id,incoming.kind,incoming.body,incoming.media) then
        raise exception 'This message ID has already been used.';
      end if;
    end if;
  when 'read' then
    update public.gigi_messages set is_read=true where recipient_id=me and not is_read and (f->>'id'='all' or sender_id=target) and gigi.pair_visible(sender_id);
  else raise exception 'Unknown action.';
  end case;
  return gigi.snapshot();
end $$;

create function public.gigi_snapshot() returns jsonb language sql security invoker set search_path='' as $$ select gigi.snapshot() $$;
create function public.gigi_action(operation text, fields jsonb) returns jsonb language sql security invoker set search_path='' as $$ select gigi.action(operation,fields) $$;

create function gigi.begin_deletion() returns void language plpgsql security definer set search_path='' as $$
begin
  update gigi.dancers set deleting=true where account_id=auth.uid();
  if not found then raise exception 'This account is unavailable.'; end if;
end $$;
create function public.gigi_begin_deletion() returns void language sql security invoker set search_path='' as $$ select gigi.begin_deletion() $$;
revoke execute on all functions in schema gigi from public, anon, authenticated;
grant usage on schema gigi to authenticated;
grant execute on function gigi.snapshot(),gigi.action(text,jsonb),gigi.member_active(),gigi.pair_visible(uuid),gigi.can_read_object(text),gigi.begin_deletion() to authenticated;
revoke all on function public.gigi_snapshot(),public.gigi_action(text,jsonb),public.gigi_begin_deletion() from public,anon,authenticated;
grant execute on function public.gigi_snapshot(),public.gigi_action(text,jsonb),public.gigi_begin_deletion() to authenticated;

insert into gigi.dancers(id,name,handle,bio,avatar) values
  ('41000000-0000-4000-8000-000000000001','Gigi Studio','gigi_studio','Dance films and practice picks from Gigi.','asset:studioAvatar');
insert into gigi.challenges(id,title,prompt,cover,starts_at,deadline) values
  ('42000000-0000-4000-8000-000000000001','Footwork Exchange','Pick a footwork phrase, change its direction, and share your take in a short clip.',
   'asset:challengeCover','2026-11-23 00:00:00+00','2026-11-30 00:00:00+00');
insert into gigi.works(id,author,caption,style,kind,media,cover,duration,challenge,tutorial,status) values
  ('43000000-0000-4000-8000-000000000001','41000000-0000-4000-8000-000000000001','Footwork Exchange','Hip-Hop','video','bundle:footwork.mp4','asset:footworkPoster',7.05,'42000000-0000-4000-8000-000000000001',true,'approved'),
  ('43000000-0000-4000-8000-000000000002','41000000-0000-4000-8000-000000000001','Studio Duet','Contemporary','video','bundle:studio.mp4','asset:studioPoster',28.00,null,true,'approved'),
  ('43000000-0000-4000-8000-000000000003','41000000-0000-4000-8000-000000000001','Neon Floorwork','Contemporary','video','bundle:neon.mp4','asset:neonPoster',14.64,null,true,'approved'),
  ('43000000-0000-4000-8000-000000000004','41000000-0000-4000-8000-000000000001','Cypher Session','Hip-Hop','video','bundle:cypher.mp4','asset:cypherPoster',8.09,null,false,'approved');

-- Only the trusted moderation service may publish or reject a pending submission.
create function public.gigi_review_work(work_id uuid, decision text, review_reason text default null)
returns void language plpgsql security definer set search_path='' as $$
begin
  if decision is null or decision not in ('approved','rejected') or
     (decision='rejected' and coalesce(length(btrim(review_reason)),0) not between 1 and 500) then
    raise exception 'Select a review decision and give a reason for rejection.';
  end if;
  update gigi.works set status=decision, reason=case when decision='rejected' then btrim(review_reason) end
  where id=work_id and status='pending';
  if not found then raise exception 'This work is no longer pending.'; end if;
end $$;
revoke all on function public.gigi_review_work(uuid,text,text) from public,anon,authenticated;
grant execute on function public.gigi_review_work(uuid,text,text) to service_role;

create table gigi.registration_limits (
  window_start timestamptz not null,
  bucket text not null,
  attempts integer not null default 0,
  primary key(window_start,bucket)
);
alter table gigi.registration_limits enable row level security;
create function public.gigi_allow_registration(ip_digest text,email_digest text) returns boolean
language plpgsql security definer set search_path='' as $$
declare
  start_time timestamptz := date_bin(interval '15 minutes',now(),'2026-01-01'::timestamptz);
  scope text;
  uses integer;
begin
  if ip_digest !~ '^[a-f0-9]{64}$' or email_digest !~ '^[a-f0-9]{64}$' or ip_digest is null or email_digest is null then
    return false;
  end if;
  delete from gigi.registration_limits where window_start < start_time - interval '1 hour';
  -- A fixed lock order covers simultaneous signups. The global ceiling also applies if a proxy changes client headers.
  foreach scope in array array['all','ip/'||ip_digest,'address/'||email_digest] loop
    insert into gigi.registration_limits as r(window_start,bucket,attempts) values(start_time,scope,1)
    on conflict(window_start,bucket) do update set attempts=r.attempts+1 returning attempts into uses;
    if uses > (case scope when 'all' then 200 when 'ip/'||ip_digest then 12 else 4 end) then return false; end if;
  end loop;
  return true;
end $$;
revoke all on function public.gigi_allow_registration(text,text) from public, anon, authenticated;
grant execute on function public.gigi_allow_registration(text,text) to service_role;
