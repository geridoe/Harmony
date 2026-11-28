# Design

## Context

The `review_reaction_kind` enum already contains `heart`, `fire`, `laugh`, and
`thinking`, and `toggle_review_reaction` already toggles a single
`(review_id, profile_id, kind)` row. The iOS client currently writes and reads
only hearts. `get_review_engagement` returns maintained heart/comment totals
and the viewer's heart state. Review reporting is already implemented by
`HarmonyReportButton` and `submit_abuse_report`; Review cards expose it, but
`ReviewDetailView` does not.

## Goals / Non-Goals

**Goals:**
- Make every existing reaction kind readable and independently actionable on
  review detail.
- Preserve current heart-count consumers and permission checks.
- Reuse the existing report sheet and server-side report validation.

**Non-Goals:**
- Add reaction kinds, a new review ranking, or new notification categories.
- Add a moderation dashboard, reviewer blocking changes, or report appeal flow.
- Change review visibility, reporting reasons, rate limits, or report retention.

## Decisions

### Return bounded, exhaustive per-kind engagement from the existing RPC

Extend `get_review_engagement` with `reaction_counts` keyed by the four stable
enum values and `viewer_reactions` containing the authenticated viewer's
selected kinds. Keep `heart_count`, `comment_count`, and
`viewer_has_hearted` in the response so existing clients and heart-specific
behavior remain compatible. Compute the three additional aggregate counts
inside the permission-checked RPC rather than reading the reaction table from
Swift. Counts remain exhaustive and are not reduced when block policies hide
identity-bearing reaction rows. The existing primary key begins with
`review_id`, so one review's reaction rows can be aggregated without loading
comment or profile data.

Alternative: maintain four new counters on every review. Rejected because the
detail-only counts do not justify new write triggers, backfills, and another
set of denormalized counters while the existing reaction table is already
indexed for this bounded read. A plain invoker aggregate is also insufficient:
RLS intentionally filters reactions across blocks, while product semantics
keep aggregate counts exhaustive.

The RPC therefore uses a narrow `SECURITY DEFINER` boundary for this aggregate
only. It rejects a missing `auth.uid()`, checks `can_view_music_review` before
reading reactions, returns no reaction identities, uses a fixed empty
`search_path` with schema-qualified objects, revokes execution from `PUBLIC`
and `anon`, and grants execution only to `authenticated`. This preserves the
existing visibility decision while revealing only non-identity aggregate
counts for a review the caller may already see.

### Reuse the reaction enum and independent toggle semantics

Represent the four persisted values in a typed client enum and pass the
selected kind to the existing toggle RPC. Keep each kind independent, as the
database primary key permits multiple kinds by one reader on one review. After
a confirmed mutation, refresh the aggregate; on failure, retain the last
confirmed values and show a recoverable error rather than claiming success.

Alternative: make reactions mutually exclusive. Rejected because it would
conflict with the existing composite primary key and silently remove another
reaction when a new kind is chosen.

### Add report to detail without changing report policy

Show the existing report sheet in the review detail's non-owner actions and
preserve the owner's edit/delete menu. The existing report RPC remains the
authority for target visibility, self-report rejection, duplicate open
reports, bounded details, and rate limiting. Do not duplicate these checks in
client state.

Alternative: create a detail-specific reporting flow. Rejected because it
would duplicate existing form validation and could drift from list, profile,
and comment report behavior.

## Risks / Trade-offs

- **Per-kind aggregation adds work to the detail RPC** → Aggregate all kinds in
  one bounded query scoped to one review and validate it with realistic reaction
  row counts.
- **Legacy heart-only fixtures omit new JSON fields** → Decode missing
  `reaction_counts` and `viewer_reactions` safely during the transition, while
  the server response always emits all supported kinds.
- **A report target may become private or deleted while the sheet is open** →
  Keep the existing server-side error response in the sheet and do not dismiss
  or claim success on failure.

## Migration Plan

1. Add an additive Supabase migration replacing `get_review_engagement` to
   return per-kind counts and viewer reactions while retaining its current
   fields, grants, authentication requirement, and `can_view_music_review`
   check.
2. Update the Swift model, store action, and detail UI; keep `heart_count` as
   the feed-card summary source.
3. Deploy the migration before distributing a client that depends on the new
   fields. Roll back by restoring the prior RPC body; the enum, reaction rows,
   and report data remain untouched.
4. Verify the new aggregate and `toggle_review_reaction` under authenticated
   viewer identities with backend tests, then run simulator unit and UI tests.
