-- Owner-only exhaustive Diary browsing. Keep the original page/search RPCs
-- available for existing clients and other call sites.

create extension if not exists unaccent with schema extensions;

create index listening_history_manual_linked_review_idx
  on public.listening_history_entries(profile_id, played_at desc, id desc)
  where source = 'manual' and review_id is not null;

create function public.search_my_listening_diary_v2(
  p_query text default null,
  p_scope text default 'all',
  p_sort_order text default 'newest',
  p_cursor_played_at timestamptz default null,
  p_cursor_id uuid default null,
  p_limit integer default 50
)
returns setof public.public_listening_diary_entry
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_actor_id uuid := auth.uid();
  v_query text := nullif(btrim(coalesce(p_query, '')), '');
begin
  if v_actor_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  if p_scope is null or p_scope not in ('all', 'relistens', 'linked_opinions') then
    raise exception 'Diary scope is invalid' using errcode = '22023';
  end if;
  if p_sort_order is null or p_sort_order not in ('newest', 'oldest') then
    raise exception 'Diary sort order is invalid' using errcode = '22023';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 100 then
    raise exception 'Diary page size must be between 1 and 100' using errcode = '22023';
  end if;
  if (p_cursor_played_at is null) <> (p_cursor_id is null) then
    raise exception 'Diary cursor timestamp and id must be provided together' using errcode = '22023';
  end if;
  if v_query is not null and char_length(v_query) > 200 then
    raise exception 'Diary search must not exceed 200 characters' using errcode = '22023';
  end if;

  perform public.consume_account_rate_limit('diary_search', 120, interval '1 minute');

  return query
  select entry.id,
    entry.profile_id,
    entry.played_at,
    entry.source,
    entry.visibility,
    entry.is_relisten,
    entry.tags,
    case
      when entry.review_id is null or public.can_view_music_review(entry.review_id)
        then entry.review_id
      else null
    end,
    entry.rating,
    case
      when track.id is null then null
      else pg_catalog.jsonb_build_object(
        'id', track.id,
        'title', track.title,
        'artist', track.artist,
        'album', track.album,
        'duration_ms', track.duration_ms,
        'artwork_url', track.artwork_url,
        'is_explicit', track.is_explicit
      )
    end,
    pg_catalog.jsonb_build_object('display_name', profile.display_name)
  from public.listening_history_entries entry
  join public.profiles profile on profile.id = entry.profile_id
  left join public.canonical_tracks track on track.id = entry.canonical_track_id
  where entry.profile_id = v_actor_id
    and entry.source = 'manual'
    and (
      p_scope = 'all'
      or (p_scope = 'relistens' and entry.is_relisten)
      or (
        p_scope = 'linked_opinions'
        and entry.review_id is not null
        and public.can_view_music_review(entry.review_id)
      )
    )
    and (
      v_query is null
      or pg_catalog.strpos(
        extensions.unaccent(
          'extensions.unaccent'::pg_catalog.regdictionary,
          pg_catalog.lower(pg_catalog.concat_ws(
            ' ', track.title, track.artist, track.album,
            pg_catalog.array_to_string(entry.tags, ' ')
          ))
        ),
        extensions.unaccent(
          'extensions.unaccent'::pg_catalog.regdictionary,
          pg_catalog.lower(v_query)
        )
      ) > 0
    )
    and (
      p_cursor_played_at is null
      or (
        p_sort_order = 'newest'
        and (entry.played_at, entry.id) < (p_cursor_played_at, p_cursor_id)
      )
      or (
        p_sort_order = 'oldest'
        and (entry.played_at, entry.id) > (p_cursor_played_at, p_cursor_id)
      )
    )
  order by
    case when p_sort_order = 'newest' then entry.played_at end desc,
    case when p_sort_order = 'newest' then entry.id end desc,
    case when p_sort_order = 'oldest' then entry.played_at end asc,
    case when p_sort_order = 'oldest' then entry.id end asc
  limit p_limit;
end;
$$;

revoke all on function public.search_my_listening_diary_v2(text, text, text, timestamptz, uuid, integer)
  from public, anon;
grant execute on function public.search_my_listening_diary_v2(text, text, text, timestamptz, uuid, integer)
  to authenticated;

comment on function public.search_my_listening_diary_v2(text, text, text, timestamptz, uuid, integer)
  is 'Owner-only exhaustive Diary search with metadata/tag matching, filter-before-limit semantics, and stable bidirectional keyset pagination.';
