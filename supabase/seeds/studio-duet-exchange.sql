-- Restore the published seven-day event when provisioning the editorial catalogue.
-- The existing tutorial retains its ID, media, comments and engagement.
begin;

insert into gigi.challenges (id, title, prompt, cover, starts_at, deadline)
select 'a2eb7134-2f29-4b69-8c85-4ea835c96ffd'::uuid, 'Studio Duet Exchange',
       'Choose eight counts from Studio Duet and film your own version, solo or with a partner.', w.cover,
       '2026-11-30 08:55:20.689585+00'::timestamptz, '2026-12-07 08:55:20.689585+00'::timestamptz
from gigi.works w
where w.id = '43000000-0000-4000-8000-000000000002'
  and w.tutorial and w.status = 'approved' and w.media = 'bundle:studio.mp4'
on conflict (id) do nothing;

update gigi.works w set challenge = c.id
from gigi.challenges c
where c.id = 'a2eb7134-2f29-4b69-8c85-4ea835c96ffd' and w.challenge is null
  and w.id = '43000000-0000-4000-8000-000000000002'
  and w.tutorial and w.status = 'approved' and w.media = 'bundle:studio.mp4';

commit;
