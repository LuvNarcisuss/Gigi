-- Only the Edge handler may place an account into deletion after checking its JWT and explicit confirmation.
create function public.gigi_prepare_deletion(member_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
  update gigi.dancers set deleting=true where account_id=member_id;
  if not found then raise exception 'This account is unavailable.'; end if;
end $$;
revoke all on function public.gigi_prepare_deletion(uuid) from public,anon,authenticated;
grant execute on function public.gigi_prepare_deletion(uuid) to service_role;
revoke all on function public.gigi_begin_deletion(),gigi.begin_deletion() from public,anon,authenticated,service_role;
