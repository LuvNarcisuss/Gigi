create or replace function gigi.action(op text, f jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  me uuid := auth.uid();
  target uuid;
  boundary public.gigi_messages%rowtype;
  desired boolean;
begin
  if op is null then raise exception 'Choose an inbox action.'; end if;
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
  -- Resolve the displayed message on the server so a later incoming message stays unread.
  if op='deleteChat' or (op='read' and target is not null and f ? 'through') then
    select m.* into boundary from public.gigi_messages m where m.id=(f->>'through')::uuid
      and ((m.sender_id=me and m.recipient_id=target) or (m.recipient_id=me and m.sender_id=target));
    if not found then raise exception 'This conversation has changed. Please try again.'; end if;
  end if;
  if op='read' then
    update gigi.thread_preferences set marked_unread=false
      where member=me and marked_unread and (target is null or peer=target) and gigi.pair_visible(peer);
    update public.gigi_messages set is_read=true where recipient_id=me and not is_read
      and (target is null or sender_id=target) and gigi.inbox_message_visible(sender_id,created_at,id)
      and (boundary.id is null or (created_at,id) <= (boundary.created_at,boundary.id));
    return gigi.snapshot();
  end if;

  if op='deleteChat' then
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
