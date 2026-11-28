begin;

create or replace function public.get_review_engagement(p_review_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_heart_count bigint;
  v_comment_count bigint;
  v_reaction_counts jsonb;
  v_viewer_reactions jsonb;
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  if not public.can_view_music_review(p_review_id) then
    raise exception 'review unavailable' using errcode = '42501';
  end if;

  select review.heart_count, review.comment_count
    into v_heart_count, v_comment_count
  from public.music_reviews review
  where review.id = p_review_id;

  select jsonb_build_object(
    'heart', count(*) filter (where reaction.kind = 'heart'),
    'fire', count(*) filter (where reaction.kind = 'fire'),
    'laugh', count(*) filter (where reaction.kind = 'laugh'),
    'thinking', count(*) filter (where reaction.kind = 'thinking')
  )
    into v_reaction_counts
  from public.review_reactions reaction
  where reaction.review_id = p_review_id;

  select coalesce(
    jsonb_agg(reaction.kind::text order by reaction.kind::text),
    '[]'::jsonb
  )
    into v_viewer_reactions
  from public.review_reactions reaction
  where reaction.review_id = p_review_id
    and reaction.profile_id = auth.uid();

  return jsonb_build_object(
    'heart_count', v_heart_count,
    'comment_count', v_comment_count,
    'viewer_has_hearted', v_viewer_reactions ? 'heart',
    'reaction_counts', v_reaction_counts,
    'viewer_reactions', v_viewer_reactions
  );
end;
$$;

revoke all on function public.get_review_engagement(uuid) from public, anon;
grant execute on function public.get_review_engagement(uuid) to authenticated;

comment on function public.get_review_engagement(uuid) is
  'Exhaustive aggregate reaction/comment totals and the authenticated caller reaction state for one visible review; reaction identities remain hidden by RLS.';

commit;
