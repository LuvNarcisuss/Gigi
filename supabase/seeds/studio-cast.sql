-- Gigi Studio's editorial cast. Apply to the dedicated Gigi project after uploading the credited media.
-- A second run exits before changing previously published content or member activity.
begin;
select pg_advisory_xact_lock(hashtextextended('gigi/studio-cast/v1',0));
create temporary table studio_cast (
  position integer primary key, id uuid unique, email text, name text, handle text unique,
  city text, bio text, avatar text, cover text
) on commit drop;
insert into studio_cast values
  (1, '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'gigi.studio.aria.vale@example.com', 'Aria Vale', 'aria.vale', 'Los Angeles', 'Grooves with easy shoulders and a heavy downbeat. | Fictional dancer from Gigi Studio.', 'storage:46d9e1e7-ba33-4106-b6c7-60c52e911ff7/5be9d759-0ead-5f1a-af5f-00043f1b7791.jpg', 'storage:46d9e1e7-ba33-4106-b6c7-60c52e911ff7/588d49b0-0df8-56d8-acbd-e12af47cbc88.jpg'),
  (2, '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'gigi.studio.blair.ellis@example.com', 'Blair Ellis', 'blair.ellis', 'London', 'Light, shadow and a good suspension. Contemporary practice. | Fictional dancer from Gigi Studio.', 'storage:9a731d7a-cd5b-4a7d-86ff-412a0a768d67/e55c6f87-9aae-53d9-9e9a-0f3a58a41445.jpg', 'storage:9a731d7a-cd5b-4a7d-86ff-412a0a768d67/e900c890-c1a2-5d2d-94d6-0c48892d6c0f.jpg'),
  (3, 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', 'gigi.studio.cleo.lane@example.com', 'Cleo Lane', 'cleo.lane', 'Berlin', 'Sneakers on concrete. Finding a new pocket in each loop. | Fictional dancer from Gigi Studio.', 'storage:b6b90da7-6cc4-4044-ac87-b26d7f6832cc/e92ca744-447e-5714-93a0-a0efe68bbd21.jpg', 'storage:b6b90da7-6cc4-4044-ac87-b26d7f6832cc/e8ff0b65-0624-58f6-ade6-12045555770b.jpg'),
  (4, '421fa40b-bc0b-4253-b166-6e818e141ab0', 'gigi.studio.eden.hart@example.com', 'Eden Hart', 'eden.hart', 'Brooklyn', 'A little freestyle for the walk home. | Fictional dancer from Gigi Studio.', 'storage:421fa40b-bc0b-4253-b166-6e818e141ab0/29a8d4c1-0910-5c02-aa7c-ff5d2e943ae4.jpg', 'storage:421fa40b-bc0b-4253-b166-6e818e141ab0/9b0835ea-3ab5-5600-9464-ac9a09b1bd65.jpg'),
  (5, '4841758b-5ff3-4b30-ac52-0083745127de', 'gigi.studio.isla.reed@example.com', 'Isla Reed', 'isla.reed', 'Barcelona', 'Soft landings and long lines. Always working on the transition. | Fictional dancer from Gigi Studio.', 'storage:4841758b-5ff3-4b30-ac52-0083745127de/2af2109a-4cdb-557d-8856-4141abb1443d.jpg', 'storage:4841758b-5ff3-4b30-ac52-0083745127de/34a22cff-eafd-598b-877d-7580e20af15b.jpg'),
  (6, 'cc024c82-a708-4446-aa35-bfa6526680ba', 'gigi.studio.jules.avery@example.com', 'Jules Avery', 'jules.avery', 'Chicago', 'Partner work, borrowed counts and late studio nights. | Fictional dancer from Gigi Studio.', 'storage:cc024c82-a708-4446-aa35-bfa6526680ba/06d7568c-1cfc-57dd-a64d-7dd66c245756.jpg', 'storage:cc024c82-a708-4446-aa35-bfa6526680ba/373bc039-b8f2-5745-8981-dcebf6c46818.jpg'),
  (7, 'edd191bb-20f5-4c61-8008-f83da23aa7a9', 'gigi.studio.nora.wynn@example.com', 'Nora Wynn', 'nora.wynn', 'Toronto', 'Turns, breath and room to travel across the floor. | Fictional dancer from Gigi Studio.', 'storage:edd191bb-20f5-4c61-8008-f83da23aa7a9/1dd63512-7633-5ad3-a2cc-fad3c2c6cb32.jpg', 'storage:edd191bb-20f5-4c61-8008-f83da23aa7a9/eea3ff70-69f3-5021-8872-b8c8c22b4618.jpg'),
  (8, '68b70d8e-9234-451f-acc1-fc6f692b8009', 'gigi.studio.tess.monroe@example.com', 'Tess Monroe', 'tess.monroe', 'Paris', 'Barre notes and small discoveries from rehearsal. | Fictional dancer from Gigi Studio.', 'storage:68b70d8e-9234-451f-acc1-fc6f692b8009/41f6b6a5-f37e-5a0a-8950-b37d535f9e24.jpg', 'storage:68b70d8e-9234-451f-acc1-fc6f692b8009/2dd754f1-752c-5859-a834-6efc86b6a075.jpg');

create temporary table studio_posts (
  id uuid primary key, author uuid, caption text, style text, kind text, media text,
  cover text, duration numeric, challenge uuid, tutorial boolean, minutes_ago integer
) on commit drop;
insert into studio_posts values
  ('5e9c4a4d-6cb6-5c45-95ed-9980b7ecc163', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'Bounce from the shoulders', 'Street Jazz', 'video', 'storage:46d9e1e7-ba33-4106-b6c7-60c52e911ff7/d8f3fd2a-147f-5246-8fb3-835d74dced3d.mp4', 'storage:46d9e1e7-ba33-4106-b6c7-60c52e911ff7/655681b0-0798-5c9f-a2ac-8bf0504f93a3.jpg', 14.87, null, true, 3),
  ('1c9776a9-d348-5a68-a547-ee2cd2313f9f', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'Holding the bridge for one more beat', 'Street Jazz', 'photo', 'storage:46d9e1e7-ba33-4106-b6c7-60c52e911ff7/da958ec2-699e-5049-bbbd-c86bd170659f.jpg', 'storage:46d9e1e7-ba33-4106-b6c7-60c52e911ff7/da958ec2-699e-5049-bbbd-c86bd170659f.jpg', 0, null, false, 210),
  ('2dedef03-a505-5242-beb7-37837b213086', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'Float the last count', 'Contemporary', 'video', 'storage:9a731d7a-cd5b-4a7d-86ff-412a0a768d67/3cf14d30-270f-539d-91d8-ff78107d76e2.mp4', 'storage:9a731d7a-cd5b-4a7d-86ff-412a0a768d67/a24017cb-d896-5f68-ac8c-995cc623b5e4.jpg', 30.53, null, true, 12),
  ('056b7958-ee0b-5df9-add4-05327d3f2253', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'A side stretch between rehearsals', 'Contemporary', 'photo', 'storage:9a731d7a-cd5b-4a7d-86ff-412a0a768d67/262a97bb-a2d6-5786-9243-fb8087d4dbe6.jpg', 'storage:9a731d7a-cd5b-4a7d-86ff-412a0a768d67/262a97bb-a2d6-5786-9243-fb8087d4dbe6.jpg', 0, null, false, 237),
  ('40299da8-d4d5-5164-9407-2bef0b970e19', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', 'Red kicks on the night court', 'Hip-Hop', 'video', 'storage:b6b90da7-6cc4-4044-ac87-b26d7f6832cc/0fc79604-f739-5616-92c2-b184e4f4c134.mp4', 'storage:b6b90da7-6cc4-4044-ac87-b26d7f6832cc/89adc9f8-f24f-5960-8de8-e076d67b777c.jpg', 21.52, '42000000-0000-4000-8000-000000000001', false, 24),
  ('700d0c9d-30fa-520f-aaef-66357aba7382', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', 'Floor freezes with the crew', 'Hip-Hop', 'photo', 'storage:b6b90da7-6cc4-4044-ac87-b26d7f6832cc/3b774602-7600-53ca-a95c-bc44ca6dbb88.jpg', 'storage:b6b90da7-6cc4-4044-ac87-b26d7f6832cc/3b774602-7600-53ca-a95c-bc44ca6dbb88.jpg', 0, null, false, 264),
  ('a8fb6c3f-ced1-5e8c-b791-c369a9eb6603', '421fa40b-bc0b-4253-b166-6e818e141ab0', 'Let the backbeat lead', 'Freestyle', 'video', 'storage:421fa40b-bc0b-4253-b166-6e818e141ab0/23291d97-8796-5145-8b72-aa3f685fab03.mp4', 'storage:421fa40b-bc0b-4253-b166-6e818e141ab0/383e2212-8bfb-5209-b928-508a2d39735b.jpg', 17.68, null, true, 35),
  ('d5411617-d099-5b76-8dc3-e19723cd80e2', '421fa40b-bc0b-4253-b166-6e818e141ab0', 'One accent under the violet lights', 'Freestyle', 'photo', 'storage:421fa40b-bc0b-4253-b166-6e818e141ab0/0455fd02-7d64-5a63-91d8-0f5a2aa1cb1e.jpg', 'storage:421fa40b-bc0b-4253-b166-6e818e141ab0/0455fd02-7d64-5a63-91d8-0f5a2aa1cb1e.jpg', 0, null, false, 291),
  ('db41e2de-8ab2-5b72-a94a-ed41264f9b34', '4841758b-5ff3-4b30-ac52-0083745127de', 'Reach past the next step', 'Modern', 'video', 'storage:4841758b-5ff3-4b30-ac52-0083745127de/9beeb86e-f035-5d2f-b7fd-0aa6e6a33c4f.mp4', 'storage:4841758b-5ff3-4b30-ac52-0083745127de/f9925e61-f2d3-5af7-a41d-493959710e7f.jpg', 15.14, '42000000-0000-4000-8000-000000000001', false, 52),
  ('af6267f6-6bbf-5553-974e-4ffef6f21c3c', '4841758b-5ff3-4b30-ac52-0083745127de', 'Finding a line along the old brick', 'Modern', 'photo', 'storage:4841758b-5ff3-4b30-ac52-0083745127de/74b253b6-ed2d-5e4c-9499-957a81d02059.jpg', 'storage:4841758b-5ff3-4b30-ac52-0083745127de/74b253b6-ed2d-5e4c-9499-957a81d02059.jpg', 0, null, false, 318),
  ('d17e0d70-3a9c-5e86-b919-376369b61a70', 'cc024c82-a708-4446-aa35-bfa6526680ba', 'Trade places in the haze', 'Duet', 'video', 'storage:cc024c82-a708-4446-aa35-bfa6526680ba/01462120-f707-5753-8ffe-fa7d928c721c.mp4', 'storage:cc024c82-a708-4446-aa35-bfa6526680ba/0f4efbfd-d71e-5eb6-8830-ecc23aa5ee51.jpg', 18.29, null, true, 65),
  ('cb42c350-e779-51e6-b7f8-c53c5b16026e', 'cc024c82-a708-4446-aa35-bfa6526680ba', 'Shapes against a painted wall', 'Duet', 'photo', 'storage:cc024c82-a708-4446-aa35-bfa6526680ba/dad77ba7-6d5e-5bad-806d-5ce833f0b7be.jpg', 'storage:cc024c82-a708-4446-aa35-bfa6526680ba/dad77ba7-6d5e-5bad-806d-5ce833f0b7be.jpg', 0, null, false, 345),
  ('b31e7781-199b-5465-bf61-8eb93a39d9b7', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', 'Travel through the turn', 'Lyrical', 'video', 'storage:edd191bb-20f5-4c61-8008-f83da23aa7a9/c30cb79a-cc15-5bab-8d70-a41484a1e9f1.mp4', 'storage:edd191bb-20f5-4c61-8008-f83da23aa7a9/2a9baa32-3a5c-5d23-a20c-8f9ec1608d8c.jpg', 20.44, '42000000-0000-4000-8000-000000000001', false, 81),
  ('09e02d5c-05b6-5c8f-9d94-31f74335fb95', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', 'An extension held in silence', 'Lyrical', 'photo', 'storage:edd191bb-20f5-4c61-8008-f83da23aa7a9/097aba95-288f-5ff1-8792-2d68be3f54b0.jpg', 'storage:edd191bb-20f5-4c61-8008-f83da23aa7a9/097aba95-288f-5ff1-8792-2d68be3f54b0.jpg', 0, null, false, 372),
  ('9a5d0224-6974-5bff-890e-4c4072f545ed', '68b70d8e-9234-451f-acc1-fc6f692b8009', 'Open the arms through fifth', 'Ballet', 'video', 'storage:68b70d8e-9234-451f-acc1-fc6f692b8009/2c5fc2ff-2bf8-5581-ad48-5ca65259d70c.mp4', 'storage:68b70d8e-9234-451f-acc1-fc6f692b8009/c1844cea-eb62-5e22-856f-88bdf4f01292.jpg', 25.32, null, false, 94),
  ('c74fe951-ea76-5af6-8d6e-ca08a66b7f69', '68b70d8e-9234-451f-acc1-fc6f692b8009', 'Quiet morning at the barre', 'Ballet', 'photo', 'storage:68b70d8e-9234-451f-acc1-fc6f692b8009/95c5ae41-08ce-5923-96d8-11e6cd84b42d.jpg', 'storage:68b70d8e-9234-451f-acc1-fc6f692b8009/95c5ae41-08ce-5923-96d8-11e6cd84b42d.jpg', 0, null, false, 399);

do $$
begin
  if exists (select 1 from studio_posts p join gigi.works w on w.id=p.id and w.author=p.author) then return; end if;
  if (select count(*) from studio_cast c join auth.users u on u.id=c.id and u.email=c.email
       join gigi.dancers d on d.account_id=c.id and not d.deleting) <> 8 then
    raise exception 'The dedicated studio identities must already exist.';
  end if;
  if exists (select 1 from (select id as owner, avatar as ref from studio_cast union select id, cover from studio_cast
               union select author, media from studio_posts union select author, cover from studio_posts) r
             where not exists (select 1 from storage.objects o where o.bucket_id='gigi-media'
                  and o.name=substr(r.ref,9) and o.owner_id=r.owner::text)) then
    raise exception 'Some studio media is missing or belongs to another account.';
  end if;

update gigi.dancers d set name=c.name, handle=c.handle, city=c.city, bio=c.bio, avatar=c.avatar, cover=c.cover
from studio_cast c where d.account_id=c.id and d.handle='dancer_' || replace(c.id::text,'-','');

insert into gigi.works (id,author,caption,style,kind,media,cover,duration,challenge,tutorial,status,created_at)
select id,author,caption,style,kind,media,cover,duration,challenge,tutorial,'approved',
       now() - minutes_ago * interval '1 minute' from studio_posts
on conflict (id) do nothing;

insert into gigi.follows(member,peer)
select a.id,b.id from studio_cast a cross join studio_cast b
where mod(b.position - a.position + 8,8) in (1,3,6)
   or (a.position=1 and b.position in (3,5))
on conflict do nothing;

insert into gigi.reactions(member,work,kind,created_at)
select c.id,p.id,k.kind,w.created_at + (c.position * interval '5 seconds')
from studio_cast c cross join studio_posts p join studio_cast a on a.id=p.author
join gigi.works w on w.id=p.id cross join (values ('like'),('save')) k(kind)
where c.id<>p.author and
  ((k.kind='like' and mod(c.position-a.position+8,8) between 1 and (2 + mod(a.position,4)))
   or (k.kind='save' and mod(c.position-a.position+8,8) between 1 and (1 + mod(a.position,3))))
on conflict do nothing;

insert into gigi.comments(id,author,work,body,created_at)
select v.id::uuid,v.author::uuid,v.work::uuid,v.body,now()-v.age*interval '1 minute'
from (values
  ('cb83a881-dbc9-5107-af83-21af86c7a108', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', '5e9c4a4d-6cb6-5c45-95ed-9980b7ecc163', 'The shoulders make that groove look so light.', 2.4000000000000004),
  ('89b609c3-9ab6-5fcc-aca0-d7573e518340', '421fa40b-bc0b-4253-b166-6e818e141ab0', '5e9c4a4d-6cb6-5c45-95ed-9980b7ecc163', 'The pause before the last hit is my favorite.', 1.7999999999999998),
  ('062ac274-8ee4-5a45-aee2-a9e8b062405d', 'cc024c82-a708-4446-aa35-bfa6526680ba', '5e9c4a4d-6cb6-5c45-95ed-9980b7ecc163', 'I tried the last eight on the other side today.', 1.1999999999999997),
  ('65ef6de2-dab1-5ac7-aa80-8ab5ce869ddd', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', '1c9776a9-d348-5a68-a547-ee2cd2313f9f', 'That backbend is all about the planted foot.', 45),
  ('78f23a86-7caf-52dc-808e-75d78d659a5d', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', '2dedef03-a505-5242-beb7-37837b213086', 'That suspension against the pink lights is beautiful.', 9.600000000000001),
  ('c2e20b0b-77d8-56ed-a2c0-71c53ff8eda4', '4841758b-5ff3-4b30-ac52-0083745127de', '2dedef03-a505-5242-beb7-37837b213086', 'Watching the lift again to catch the timing.', 7.199999999999999),
  ('67a0dbfa-08a0-5fe4-bf16-7e3e25d54c95', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', '2dedef03-a505-5242-beb7-37837b213086', 'The silhouette makes the landing easy to follow.', 4.799999999999999),
  ('7ca18add-351a-591c-b55b-ad952df2e9a0', '421fa40b-bc0b-4253-b166-6e818e141ab0', '056b7958-ee0b-5df9-add4-05327d3f2253', 'Love how the arm keeps the stretch moving.', 46),
  ('57864988-05e8-510c-81bf-f1bf1b68d94e', '421fa40b-bc0b-4253-b166-6e818e141ab0', '40299da8-d4d5-5164-9407-2bef0b970e19', 'The red pants make every weight change readable.', 19.200000000000003),
  ('9e25c656-ee5d-5acc-97a8-cdf76983c141', 'cc024c82-a708-4446-aa35-bfa6526680ba', '40299da8-d4d5-5164-9407-2bef0b970e19', 'That second pivot is going in my warm-up.', 14.399999999999999),
  ('67a90c7c-7300-527d-9510-9f2543c0d3cf', '68b70d8e-9234-451f-acc1-fc6f692b8009', '40299da8-d4d5-5164-9407-2bef0b970e19', 'The court lines are a perfect guide for footwork.', 9.599999999999998),
  ('39389947-a8a9-5c8f-ab67-6287e176c4f3', '4841758b-5ff3-4b30-ac52-0083745127de', '700d0c9d-30fa-520f-aaef-66357aba7382', 'That freeze is strong all the way to the fingertips.', 47),
  ('fc18d616-bf6d-55ed-9345-faf33fafdaf3', '4841758b-5ff3-4b30-ac52-0083745127de', 'a8fb6c3f-ced1-5e8c-b791-c369a9eb6603', 'The backbeat really shows in that shoulder drop.', 28.0),
  ('0c60124a-53be-59ef-ade5-224a9918ec74', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', 'a8fb6c3f-ced1-5e8c-b791-c369a9eb6603', 'I counted the opening twice before it clicked.', 21.0),
  ('fac0f372-cd4c-5c70-a987-57706206e486', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'a8fb6c3f-ced1-5e8c-b791-c369a9eb6603', 'The hand accents land right on the beat.', 13.999999999999996),
  ('4cfa2f00-db33-58f0-ad53-1caa1157d2de', 'cc024c82-a708-4446-aa35-bfa6526680ba', 'd5411617-d099-5b76-8dc3-e19723cd80e2', 'The light on the sleeve catches the whole gesture.', 48),
  ('3f4aedbd-d340-57d1-a8b3-6c4582abbd9d', 'cc024c82-a708-4446-aa35-bfa6526680ba', 'db41e2de-8ab2-5b72-a94a-ed41264f9b34', 'The way the arms keep moving through the turn!', 41.6),
  ('117c8956-210c-593c-9e6f-7434795b3293', '68b70d8e-9234-451f-acc1-fc6f692b8009', 'db41e2de-8ab2-5b72-a94a-ed41264f9b34', 'Trying the reach with a softer knee next time.', 31.2),
  ('8b52c99c-60f5-5de4-afb2-e0ab7cc8a06b', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'db41e2de-8ab2-5b72-a94a-ed41264f9b34', 'There is so much space in the last two counts.', 20.799999999999997),
  ('a8f2206d-9212-59a7-aea7-bf20556ae2f2', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', 'af6267f6-6bbf-5553-974e-4ffef6f21c3c', 'The angle of the wall frames the kick perfectly.', 49),
  ('11649d21-6d3a-5e8b-8716-38b8494ead5b', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', 'd17e0d70-3a9c-5e86-b919-376369b61a70', 'The dancers trade the light as well as their spots.', 52.0),
  ('765375d2-f857-5fa9-a5e3-160b5992b9ac', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'd17e0d70-3a9c-5e86-b919-376369b61a70', 'I like how each partner leaves room for the other.', 39.0),
  ('be955c60-e242-5376-980a-0345a7514484', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', 'd17e0d70-3a9c-5e86-b919-376369b61a70', 'The colored light makes the timing easy to track.', 25.999999999999993),
  ('ad237657-5290-5b0d-a758-9ef5f451cf71', '68b70d8e-9234-451f-acc1-fc6f692b8009', 'cb42c350-e779-51e6-b7f8-c53c5b16026e', 'The painted wall feels like part of the phrase.', 50),
  ('b8c013af-dcb5-585c-87d3-9355e17c5c03', '68b70d8e-9234-451f-acc1-fc6f692b8009', 'b31e7781-199b-5465-bf61-8eb93a39d9b7', 'The skirt shows exactly where that turn starts.', 64.8),
  ('48ab7a3b-e14d-5b87-8fda-724fe11e14f7', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'b31e7781-199b-5465-bf61-8eb93a39d9b7', 'That traveling turn looks so even on both sides.', 48.6),
  ('3eea6ff7-8b73-5477-8631-b8014bd7eac0', '421fa40b-bc0b-4253-b166-6e818e141ab0', 'b31e7781-199b-5465-bf61-8eb93a39d9b7', 'The end of the phrase is softer than I expected.', 32.39999999999999),
  ('3118fdcd-a714-5e07-a631-8c71d1458497', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', '09e02d5c-05b6-5c8f-9d94-31f74335fb95', 'Beautiful control in that held extension.', 51),
  ('5deb422f-843c-51ab-b714-5cac57bbed9c', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', '9a5d0224-6974-5bff-890e-4c4072f545ed', 'The port de bras stays smooth through the change.', 75.2),
  ('bf03888c-859d-51f5-b1e0-170e18bb8d8b', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', '9a5d0224-6974-5bff-890e-4c4072f545ed', 'I watched the arm pathway twice.', 56.4),
  ('3be1cee1-93a0-53e4-9089-365213f0a2a4', '4841758b-5ff3-4b30-ac52-0083745127de', '9a5d0224-6974-5bff-890e-4c4072f545ed', 'Keeping the shoulders low really opens the line.', 37.599999999999994),
  ('1cbf75b0-7410-50f8-8d56-5265e7b782ef', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'c74fe951-ea76-5af6-8d6e-ca08a66b7f69', 'The window light makes the studio feel so calm.', 52),
  ('9b8f3eb6-54b1-5f9a-a07f-a768a9511eab', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', '43000000-0000-4000-8000-000000000001', 'Switching direction on the last count is a great prompt.', 27),
  ('80b43424-496c-5aef-b0f1-2744a4bfac3d', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', '43000000-0000-4000-8000-000000000001', 'The second run-through helped me hear the pause.', 34),
  ('b8b1f891-b1c2-53b3-ab41-173e432b542b', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', '43000000-0000-4000-8000-000000000001', 'Taking this footwork outside for a change.', 41)
) as v(id,author,work,body,age)
on conflict (id) do nothing;

-- All participants in these conversations are members of this fictional cast.
insert into public.gigi_messages(id,sender_id,recipient_id,kind,body,created_at)
select v.id::uuid,v.sender::uuid,v.recipient::uuid,'text',v.body,now()-v.age*interval '1 minute'
from (values
  ('c83f3cee-6e4a-54cf-87eb-9a19e572d59b', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'I saved your studio loop. Was the lift on seven?', 20),
  ('1bf9ec9e-7138-5219-822d-e4d97137d50e', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'Yes, just after six. Try holding the landing for one count.', 15),
  ('674cd0ce-3c24-568d-85a2-1dec6ac61bf7', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'That did it. Thanks for the timing cue!', 10),
  ('4c4c3237-0b7d-5ad6-8d54-f74042e87639', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'Want to trade an eight for the court challenge?', 54),
  ('6cda10f6-c764-5741-bf16-6322e92a34c0', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', 'Absolutely. I will start with the shoulder groove.', 49),
  ('161df547-72a6-5fe8-bd11-7741a58436d8', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'Perfect. I will take the change of direction.', 44),
  ('7d80701e-e3a8-5398-b935-5f827005e082', '421fa40b-bc0b-4253-b166-6e818e141ab0', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'The street-jazz clip is in my practice list.', 88),
  ('53cc08b4-8d09-5626-929d-689b51c0176a', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', '421fa40b-bc0b-4253-b166-6e818e141ab0', 'Try it slower first. The pause is the best part.', 83),
  ('4e9571bc-ba33-5e42-a91f-89a92aeec7fc', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', '4841758b-5ff3-4b30-ac52-0083745127de', 'Your reach through the turn is lovely.', 122),
  ('dc996321-872f-5091-b447-fcfe023b6349', '4841758b-5ff3-4b30-ac52-0083745127de', '46d9e1e7-ba33-4106-b6c7-60c52e911ff7', 'Thank you! I let the arm finish before the next step.', 117),
  ('96401829-7218-5784-a1e8-3a831e0a6cf8', 'cc024c82-a708-4446-aa35-bfa6526680ba', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'How much space do you leave in the partner switch?', 156),
  ('590cfeaa-354f-5ac0-aa6c-1f64f82a1e4f', '9a731d7a-cd5b-4a7d-86ff-412a0a768d67', 'cc024c82-a708-4446-aa35-bfa6526680ba', 'About an arm and a half. Try marking it first.', 151),
  ('4a147850-b5f1-57d6-ae8f-e578c1f4d1f3', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', '68b70d8e-9234-451f-acc1-fc6f692b8009', 'I am working on a steadier finish to the traveling turn.', 190),
  ('043945db-341e-5872-9a09-5878acc1bc33', '68b70d8e-9234-451f-acc1-fc6f692b8009', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', 'Spot the front a little longer. That usually helps me.', 185),
  ('20fc64e7-28d6-5bf3-ae09-2b4ed33d9e5f', '68b70d8e-9234-451f-acc1-fc6f692b8009', '4841758b-5ff3-4b30-ac52-0083745127de', 'I have a barre phrase that might fit your warm-up.', 224),
  ('dbe3eef6-14d5-5526-95d8-1fc73f8ef0f5', '4841758b-5ff3-4b30-ac52-0083745127de', '68b70d8e-9234-451f-acc1-fc6f692b8009', 'I would love to try it before rehearsal.', 219),
  ('7ef92ec8-6460-5f80-ae2f-a7642c5fe661', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', 'cc024c82-a708-4446-aa35-bfa6526680ba', 'The lights in that duet are unreal.', 258),
  ('849d9a4d-c103-56fb-9574-6cf0c7c989df', 'cc024c82-a708-4446-aa35-bfa6526680ba', 'b6b90da7-6cc4-4044-ac87-b26d7f6832cc', 'We marked the exchange with tape before the lights went down.', 253),
  ('64c01959-6617-5ecc-a652-47bb94b76469', '421fa40b-bc0b-4253-b166-6e818e141ab0', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', 'What are you practicing next week?', 292),
  ('e7475324-edf5-5ae4-84a3-27d5fb1f165f', 'edd191bb-20f5-4c61-8008-f83da23aa7a9', '421fa40b-bc0b-4253-b166-6e818e141ab0', 'A short phrase with one slow turn and two quick changes.', 287)
) as v(id,sender,recipient,body,age)
on conflict (id) do nothing;
end $$;
commit;
