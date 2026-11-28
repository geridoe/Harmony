begin;

create extension if not exists pgtap with schema extensions;

select extensions.plan(14);

insert into auth.users (
  id,
  aud,
  role,
  email,
  encrypted_password,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data,
  created_at,
  updated_at,
  is_anonymous
)
values
  (
    '9a000000-0000-0000-0000-000000000001',
    'authenticated',
    'authenticated',
    'review-engagement-owner@example.test',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{"name":"Review engagement owner"}',
    now(),
    now(),
    true
  ),
  (
    '9a000000-0000-0000-0000-000000000002',
    'authenticated',
    'authenticated',
    'review-engagement-reader@example.test',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{"name":"Review engagement reader"}',
    now(),
    now(),
    true
  ),
  (
    '9a000000-0000-0000-0000-000000000003',
    'authenticated',
    'authenticated',
    'review-engagement-blocked@example.test',
    '',
    now(),
    '{"provider":"email","providers":["email"]}',
    '{"name":"Review engagement blocked reader"}',
    now(),
    now(),
    true
  );

insert into public.music_reviews (
  id,
  profile_id,
  subject_kind,
  provider,
  provider_subject_id,
  subject_title,
  subject_artist,
  rating,
  body,
  visibility
)
values
  (
    '9b000000-0000-0000-0000-000000000001',
    '9a000000-0000-0000-0000-000000000001',
    'album',
    'spotify',
    'review-engagement-public',
    'Public test album',
    'Test artist',
    4.5,
    'Public review engagement fixture.',
    'public'
  ),
  (
    '9b000000-0000-0000-0000-000000000002',
    '9a000000-0000-0000-0000-000000000001',
    'album',
    'spotify',
    'review-engagement-private',
    'Private test album',
    'Test artist',
    4.0,
    'Private review engagement fixture.',
    'private'
  );

select extensions.throws_ok(
  $$select public.get_review_engagement('9b000000-0000-0000-0000-000000000001'::uuid)$$,
  '28000',
  'authentication required',
  'anonymous calls are rejected'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '9a000000-0000-0000-0000-000000000001', true);
select extensions.is(
  public.toggle_review_reaction(
    '9b000000-0000-0000-0000-000000000001',
    'heart'
  ),
  true,
  'owner can add a heart'
);

select set_config('request.jwt.claim.sub', '9a000000-0000-0000-0000-000000000002', true);
select extensions.is(
  public.toggle_review_reaction('9b000000-0000-0000-0000-000000000001', 'heart'),
  true,
  'reader can add a heart'
);
select extensions.is(
  public.toggle_review_reaction('9b000000-0000-0000-0000-000000000001', 'fire'),
  true,
  'reader can add fire'
);
select extensions.is(
  public.toggle_review_reaction('9b000000-0000-0000-0000-000000000001', 'laugh'),
  true,
  'reader can add laugh'
);
select extensions.is(
  public.toggle_review_reaction('9b000000-0000-0000-0000-000000000001', 'thinking'),
  true,
  'reader can add thinking'
);
select extensions.is(
  public.get_review_engagement('9b000000-0000-0000-0000-000000000001')->'reaction_counts',
  '{"heart":2,"fire":1,"laugh":1,"thinking":1}'::jsonb,
  'all kinds have independent aggregate counts'
);
select extensions.is(
  public.get_review_engagement('9b000000-0000-0000-0000-000000000001')->'viewer_reactions',
  '["fire","heart","laugh","thinking"]'::jsonb,
  'reader selections include each independent kind'
);
select extensions.is(
  public.get_review_engagement('9b000000-0000-0000-0000-000000000001')->>'viewer_has_hearted',
  'true',
  'legacy heart affinity remains compatible'
);
select extensions.is(
  public.get_review_engagement('9b000000-0000-0000-0000-000000000001')->>'heart_count',
  '2',
  'non-heart reactions do not alter the heart counter'
);
select extensions.is(
  public.get_review_engagement('9b000000-0000-0000-0000-000000000001')->>'comment_count',
  '0',
  'legacy comment total remains available'
);

select set_config('request.jwt.claim.sub', '9a000000-0000-0000-0000-000000000003', true);
select extensions.is(
  public.toggle_review_reaction('9b000000-0000-0000-0000-000000000001', 'laugh'),
  true,
  'another reader can add a reaction'
);
reset role;
insert into public.profile_blocks (blocker_id, blocked_id)
values (
  '9a000000-0000-0000-0000-000000000002',
  '9a000000-0000-0000-0000-000000000003'
);
set local role authenticated;
select set_config('request.jwt.claim.sub', '9a000000-0000-0000-0000-000000000002', true);
select extensions.is(
  public.get_review_engagement('9b000000-0000-0000-0000-000000000001')->'reaction_counts'->>'laugh',
  '2',
  'aggregate includes reactions hidden by block-row policy'
);
select extensions.throws_ok(
  $$select public.get_review_engagement('9b000000-0000-0000-0000-000000000002'::uuid)$$,
  '42501',
  'review unavailable',
  'private reviews remain inaccessible'
);

select * from extensions.finish();
rollback;
