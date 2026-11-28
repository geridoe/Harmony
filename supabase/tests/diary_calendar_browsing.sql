begin;

create extension if not exists pgtap with schema extensions;

select extensions.plan(19);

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
    '9c000000-0000-0000-0000-000000000001',
    'authenticated', 'authenticated', 'diary-browse-owner@example.test', '', now(),
    '{"provider":"email","providers":["email"]}', '{"name":"Diary browse owner"}',
    now(), now(), true
  ),
  (
    '9c000000-0000-0000-0000-000000000002',
    'authenticated', 'authenticated', 'diary-browse-other@example.test', '', now(),
    '{"provider":"email","providers":["email"]}', '{"name":"Diary browse other"}',
    now(), now(), true
  );

insert into public.canonical_tracks (id, title, artist, album, duration_ms)
values (
  '9d000000-0000-0000-0000-000000000001',
  'Halo', 'Beyoncé', 'Café Bleu', 180000
);

insert into public.music_reviews (
  id, profile_id, subject_kind, canonical_track_id, rating, body, visibility
)
values (
  '9e000000-0000-0000-0000-000000000001',
  '9c000000-0000-0000-0000-000000000001',
  'track', '9d000000-0000-0000-0000-000000000001', 4.5,
  'Private linked opinion fixture.', 'private'
);

insert into public.listening_history_entries (
  id, profile_id, canonical_track_id, played_at, source, visibility,
  is_relisten, tags, review_id
)
values
  (
    '9f000000-0000-0000-0000-000000000001',
    '9c000000-0000-0000-0000-000000000001',
    '9d000000-0000-0000-0000-000000000001',
    '2026-03-01T08:30:00Z', 'manual', 'private', false, '{}', null
  ),
  (
    '9f000000-0000-0000-0000-000000000002',
    '9c000000-0000-0000-0000-000000000001',
    '9d000000-0000-0000-0000-000000000001',
    '2026-03-01T08:30:00Z', 'manual', 'private', true,
    '{"100%_real","après party"}', '9e000000-0000-0000-0000-000000000001'
  ),
  (
    '9f000000-0000-0000-0000-000000000003',
    '9c000000-0000-0000-0000-000000000001',
    '9d000000-0000-0000-0000-000000000001',
    '2026-03-01T08:30:00Z', 'manual', 'private', true,
    '{"100%_real"}', null
  ),
  (
    '9f000000-0000-0000-0000-000000000004',
    '9c000000-0000-0000-0000-000000000001',
    '9d000000-0000-0000-0000-000000000001',
    '2026-02-01T08:30:00Z', 'manual', 'private', false, '{}', null
  ),
  (
    '9f000000-0000-0000-0000-000000000005',
    '9c000000-0000-0000-0000-000000000002',
    '9d000000-0000-0000-0000-000000000001',
    '2026-03-02T08:30:00Z', 'manual', 'private', true,
    '{"100%_real"}', null
  );

select extensions.throws_ok(
  $$select * from public.search_my_listening_diary_v2()$$,
  '28000',
  'authentication required',
  'anonymous browse requests are rejected'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', '9c000000-0000-0000-0000-000000000001', true);

select extensions.is(
  (select count(*)::integer from public.search_my_listening_diary_v2(p_limit => 100)),
  4,
  'browse is bound to the authenticated owner'
);
select extensions.is(
  (select count(*)::integer from public.search_my_listening_diary_v2(p_query => 'beyonce', p_limit => 100)),
  4,
  'metadata search ignores case and diacritics'
);
select extensions.is(
  (select count(*)::integer from public.search_my_listening_diary_v2(p_query => 'apres', p_limit => 100)),
  1,
  'tag search ignores diacritics'
);
select extensions.is(
  (select count(*)::integer from public.search_my_listening_diary_v2(p_query => '%', p_limit => 100)),
  2,
  'percent is treated as a literal search character'
);
select extensions.is(
  (select count(*)::integer from public.search_my_listening_diary_v2(p_query => '_', p_limit => 100)),
  2,
  'underscore is treated as a literal search character'
);
select extensions.is(
  (select count(*)::integer from public.search_my_listening_diary_v2(p_scope => 'relistens', p_limit => 100)),
  2,
  'Relistens scope filters before pagination'
);
select extensions.is(
  (select count(*)::integer from public.search_my_listening_diary_v2(p_scope => 'linked_opinions', p_limit => 100)),
  1,
  'Linked opinions scope includes a visible private owner review'
);

select extensions.is(
  (
    select array_agg(page.id order by page.ordinality)
    from public.search_my_listening_diary_v2(p_sort_order => 'newest', p_limit => 100)
      with ordinality as page(id, profile_id, played_at, source, visibility, is_relisten, tags, review_id, rating, canonical_tracks, profiles, ordinality)
  ),
  array[
    '9f000000-0000-0000-0000-000000000003'::uuid,
    '9f000000-0000-0000-0000-000000000002'::uuid,
    '9f000000-0000-0000-0000-000000000001'::uuid,
    '9f000000-0000-0000-0000-000000000004'::uuid
  ],
  'Newest order uses descending timestamp and UUID'
);
select extensions.is(
  (
    select array_agg(page.id order by page.ordinality)
    from public.search_my_listening_diary_v2(p_sort_order => 'oldest', p_limit => 100)
      with ordinality as page(id, profile_id, played_at, source, visibility, is_relisten, tags, review_id, rating, canonical_tracks, profiles, ordinality)
  ),
  array[
    '9f000000-0000-0000-0000-000000000004'::uuid,
    '9f000000-0000-0000-0000-000000000001'::uuid,
    '9f000000-0000-0000-0000-000000000002'::uuid,
    '9f000000-0000-0000-0000-000000000003'::uuid
  ],
  'Oldest order uses ascending timestamp and UUID'
);
select extensions.is(
  (
    select array_agg(page.id order by page.ordinality)
    from public.search_my_listening_diary_v2(p_sort_order => 'oldest', p_limit => 2)
      with ordinality as page(id, profile_id, played_at, source, visibility, is_relisten, tags, review_id, rating, canonical_tracks, profiles, ordinality)
  ),
  array[
    '9f000000-0000-0000-0000-000000000004'::uuid,
    '9f000000-0000-0000-0000-000000000001'::uuid
  ],
  'first Oldest page has deterministic tied ordering'
);
select extensions.is(
  (
    select array_agg(page.id order by page.ordinality)
    from public.search_my_listening_diary_v2(
      p_sort_order => 'oldest',
      p_cursor_played_at => '2026-03-01T08:30:00Z',
      p_cursor_id => '9f000000-0000-0000-0000-000000000001',
      p_limit => 2
    ) with ordinality as page(id, profile_id, played_at, source, visibility, is_relisten, tags, review_id, rating, canonical_tracks, profiles, ordinality)
  ),
  array[
    '9f000000-0000-0000-0000-000000000002'::uuid,
    '9f000000-0000-0000-0000-000000000003'::uuid
  ],
  'second Oldest page advances with a strictly larger keyset'
);
select extensions.is(
  (
    select array_agg(page.id order by page.ordinality)
    from public.search_my_listening_diary_v2(p_sort_order => 'newest', p_limit => 2)
      with ordinality as page(id, profile_id, played_at, source, visibility, is_relisten, tags, review_id, rating, canonical_tracks, profiles, ordinality)
  ),
  array[
    '9f000000-0000-0000-0000-000000000003'::uuid,
    '9f000000-0000-0000-0000-000000000002'::uuid
  ],
  'first Newest page has deterministic tied ordering'
);
select extensions.is(
  (
    select array_agg(page.id order by page.ordinality)
    from public.search_my_listening_diary_v2(
      p_sort_order => 'newest',
      p_cursor_played_at => '2026-03-01T08:30:00Z',
      p_cursor_id => '9f000000-0000-0000-0000-000000000002',
      p_limit => 2
    ) with ordinality as page(id, profile_id, played_at, source, visibility, is_relisten, tags, review_id, rating, canonical_tracks, profiles, ordinality)
  ),
  array[
    '9f000000-0000-0000-0000-000000000001'::uuid,
    '9f000000-0000-0000-0000-000000000004'::uuid
  ],
  'second Newest page advances with a strictly smaller keyset'
);
select extensions.throws_ok(
  $$select * from public.search_my_listening_diary_v2(p_cursor_played_at => now(), p_cursor_id => null)$$,
  '22023',
  'Diary cursor timestamp and id must be provided together',
  'partial cursors are rejected'
);
select extensions.throws_ok(
  $$select * from public.search_my_listening_diary_v2(p_scope => 'other')$$,
  '22023',
  'Diary scope is invalid',
  'unknown scopes are rejected'
);
select extensions.throws_ok(
  $$select * from public.search_my_listening_diary_v2(p_sort_order => 'random')$$,
  '22023',
  'Diary sort order is invalid',
  'unknown sort orders are rejected'
);
select extensions.throws_ok(
  $$select * from public.search_my_listening_diary_v2(p_query => repeat('x', 201))$$,
  '22023',
  'Diary search must not exceed 200 characters',
  'oversized search terms are rejected'
);
select extensions.throws_ok(
  $$select * from public.search_my_listening_diary_v2(p_limit => 101)$$,
  '22023',
  'Diary page size must be between 1 and 100',
  'page limits are bounded'
);

select * from extensions.finish();
rollback;
