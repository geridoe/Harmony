# Harmony Supabase setup

This folder is a credential-free backend scaffold. It contains the schema, Row Level Security (RLS), indexes, profile trigger, and the queue command RPC. It does **not** contain a project URL, anon key, provider secret, or Apple developer token.

## Prerequisites

- A Supabase project with Email or Sign in with Apple authentication enabled.
- The [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started) and Docker for local development, or access to the Supabase SQL Editor.

## Apply the schema

From the repository root:

```bash
supabase login
supabase link --project-ref YOUR_PROJECT_REF
supabase db push
```

For local development, start Supabase first with `supabase start`, then run `supabase db reset`. Alternatively, paste the migration into the hosted project’s SQL Editor once. Do not use `supabase db push` against production until you have reviewed the migration in source control.

## Required app configuration later

The iOS app will need only the Supabase project URL and publishable/anon key, supplied through an untracked `.xcconfig` file. Do not commit a service-role key. Spotify OAuth token exchange and refresh must run in an Edge Function; its client secret belongs in Supabase Function Secrets. Query `provider_connection_statuses`, never the token-bearing `provider_connections` table.

## Spotify token exchange function

`functions/spotify-token-exchange` is an authenticated PKCE exchange boundary. The app sends its authorization code and verifier to the function; it validates the Harmony user, exchanges the code with Spotify, AES-GCM encrypts the refresh token, and writes it with the Supabase secret key. It never returns a token to iOS.

`functions/spotify-access-token` is the companion App Remote boundary. It validates the Harmony user, decrypts only that user's refresh token, refreshes it with Spotify, and returns a short-lived access token with `Cache-Control: no-store`. Refresh tokens and the Spotify client secret remain server-side.

`functions/spotify-disconnect` authenticates the current Harmony user and deletes only that user's Spotify connection, including the encrypted refresh token. The client cannot delete provider-token rows directly.

`functions/spotify-search` refreshes the current user's Spotify access token server-side, searches Spotify's catalog, reuses an eligible canonical track by ISRC, and records exact Spotify-to-canonical mappings before returning provider-neutral track metadata to iOS. It preserves explicit-content and attribution metadata and never exposes the refresh token or client secret.

`functions/spotify-history-import` is an explicit, user-triggered import of up to 20 recently played Spotify tracks. It requires the `user-read-recently-played` scope, deduplicates exact plays, resolves canonical tracks, and writes history using the user's current history visibility. Existing Spotify connections must reauthorize once to grant the added scope.

`functions/spotify-now-listening` is an explicit foreground snapshot of the connected user's current Spotify track. It resolves the canonical track and publishes a five-minute activity record using the user's current live-listening visibility; it does not poll in the background or expose playback position.

`functions/delete-account` validates the current user, removes their session and provider data through a service-role-only database function, then deletes their Supabase Auth user. The iOS client cannot invoke the cleanup RPC directly.

Before deployment, create a Spotify developer app and register the exact iOS redirect URI. Set `SPOTIFY_CLIENT_ID`, optionally `SPOTIFY_CLIENT_SECRET`, and a random 32-byte base64 `SPOTIFY_TOKEN_ENCRYPTION_KEY` as Supabase Function Secrets. The checked-in `functions/.env.example` is intentionally blank.

```bash
supabase secrets set --env-file supabase/functions/.env
supabase functions deploy spotify-token-exchange
```

## Session RPCs

`create_session(title, invite_code, playback_mode, allow_collaborator_invites, expires_at)` creates a room and makes the caller its Conductor. `join_session_by_invite(invite_code)` joins an active room as a Collaborator (and is idempotent). Generate invite codes client-side with six to eight uppercase letters/numbers, then show the unique-constraint error by generating a new code and retrying.

`end_harmony_session(session_id)` is Conductor-only and marks the room ended. `leave_harmony_session(session_id)` removes a Collaborator; Conductors must explicitly end their room instead.

## Social graph foundation

`profile_social_settings` starts live listening, history, reviews, the Loved
shelf, and the Ratings shelf at `private`. A user may expose each category to
approved followers independently. `request_social_follow(profile_id)` creates
a follower request; the target accepts or rejects it with
`respond_to_social_follow(requester_id, accept)`. `remove_social_follow(profile_id)`
removes only the caller's outgoing edge, while
`remove_social_follower(profile_id)` removes only an incoming edge.
`block_social_profile(profile_id)` removes both edges and prevents a new
request; `unblock_social_profile(profile_id)` restores the ability to request
a relationship. These operations are dedicated security-definer RPCs, not
direct client writes. The visibility helpers used by later listening activity
and review tables deny access across blocks and require an accepted follower
for follower-visible data.

`list_social_profiles(search, after_display_name, after_id, limit)` is the
bounded account-discovery path. It returns only ID/display name, excludes self
and both directions of a block, and uses stable `(lower(display_name), id)`
keyset pagination. Discovery grants no social-content visibility. Normal
profile RLS intentionally hides blocked accounts; `list_my_blocked_profiles()`
is a narrow owner-only projection used by Manage blocked and never reveals an
account merely because it blocked the caller.

Migration `202608030059_member_profile_social_graph.sql` removes authenticated
execution of the raw `social_accounts_are_blocked(left, right)` helper so a
client cannot probe arbitrary account pairs. The viewer-bound helper is also
not an exposed RPC: RLS uses
`private.viewer_social_account_is_blocked(profile_id)` from the non-exposed
schema, while trusted security-definer routines retain the raw helper for
comparisons their operation actually requires. Authenticated clients can
execute neither helper and cannot distinguish a missing target from a blocked
one through them.

`get_member_profile_overview(profile_id)` is the authoritative entry point for
a Letterboxd-style member profile. It returns identity, independent incoming
and outgoing requested/accepted relationship state, and exhaustive counts of
the Reviews, Diary, Loved music, Lists, and Ratings that this viewer is allowed
to open. The UI presents those as five separate Reviews, Ratings, Diary,
Loved, and Lists pages rather than one unbounded profile payload. A nonexistent
profile and either direction of a block return the same `profile unavailable`
error, avoiding an exact-ID existence oracle.

The same overview now includes viewer-relative `follower_count` and
`following_count`. `list_member_profile_connections(profile_id, direction,
after_display_name, after_id, limit)` backs separate Followers and Following
pages inspired by Letterboxd's member-profile graph navigation. It accepts
only `followers|following`, returns accepted relationships only, excludes
pending requests, and filters out every listed identity blocked in either
direction with the current viewer. Mutual follows appear in both directions.
Rows order by `lower(display_name), profile_id` and use the display name plus ID
as one paired keyset cursor. Missing and blocked owners share the neutral
`profile unavailable` error. `request_social_follow(profile_id)` now returns
that same error for a missing or blocked target rather than distinguishing the
two cases.

Connection rows contain minimal identity and viewer-relative outgoing/incoming
states, allowing correct Follow, Follow back, Requested, Following,
Accept/Decline, Remove follower, and Block actions even while browsing another
member's graph. Successful mutations and social Realtime refresh cached
overview totals and loaded directions; a new block immediately removes the
identity from every cached graph page.

Migration `202608030060_member_profile_overview_table_return.sql` returns the
overview through explicit table columns rather than an extended named
composite. The API shape is unchanged, but the explicit boundary prevents
hosted PostgREST from attempting an invalid composite-to-UUID coercion.

`rating_visibility` is independent of review and Loved-shelf visibility and
defaults to `private`. `list_profile_ratings(profile_id, subject_kind,
before_updated_at, before_subject_kind, before_subject_id, limit)` returns only
the current half-star rating and canonical track/album projection—including
exact provider mappings required to open the subject. It never returns
Listened, Loved, or Want-to-listen state. `get_profile_rating_distribution`
returns all ten buckets plus exhaustive total and average only for the owner or
an accepted follower when Ratings are shared; a private shelf returns no rows.

`list_profile_loved_music` is the corresponding narrow combined track/album
Loved projection. It uses `shelf_visibility` and preserves
`list_profile_loved_tracks` for installed-client compatibility. Both combined
RPCs apply `all|track|album` scope before their bound and use descending
`(updated_at, subject_kind, subject_id)` keyset pagination. All three cursor
components are required together, and a scoped continuation must keep the same
subject kind.

`publish_listening_presence(...)` writes a single user-owned, short-lived eavesdrop card. It must expire within ten minutes and is hidden by RLS unless its owner allows the viewer. `stop_listening_presence()` removes it. `record_listening_history(...)` is the user-owned history path; `record_harmony_plays` is a separate default-off consent setting, and history visibility remains independently private or follower-visible. Harmony never imports a provider’s data without an explicit user choice.

`create_music_review(...)` creates a follower/private/public review of a canonical track or provider-addressed album. Its rating is optional; a row must contain either a valid half-star rating or nonblank writing. Clearing a review rating intentionally clears the current subject rating, while any linked Diary rating remains an independent historical snapshot. Owners can edit or soft-delete it through `update_music_review(...)` and `delete_music_review(...)`. Visible viewers can use `add_review_comment(...)` and `toggle_review_reaction(...)`; comment authors or the parent-review owner can soft-delete a comment through the guarded RPC. RLS reevaluates the review’s visibility and blocks before granting access.

One active written review is allowed per owner and canonical song or album.
Duplicate creation returns HTTP 409 with stable detail
`music_review_already_exists`; `get_my_active_music_review(...)` resolves the
existing opinion for Edit. The migration refuses to guess among legacy
duplicates, optional Diary creation rolls back on a review conflict, and soft
deletion releases the subject without erasing the old authored row.

Review collections read transactionally maintained `heart_count` and
`comment_count` columns instead of embedding every child row.
`list_following_reviews(subject_kind, before_created_at, before_id, limit)` is
the dedicated written-review stream: it requires an accepted outgoing follow,
rechecks current Followers visibility and blocks, filters Songs/Albums before
its keyset limit, and excludes legacy blank-body rows. `get_my_rating_distribution`
returns all ten half-star buckets plus an exhaustive total and average from
current track/album subject state; it does not derive Ratings from loaded
review pages.
`list_review_comments(review_id, before_created_at, before_id, limit)` returns
newest-first active comments with a paired `(created_at, id)` keyset cursor and
a 1–100 row bound. `get_review_engagement(review_id)` returns the compatible
`heart_count`, `comment_count`, and `viewer_has_hearted` fields plus
`reaction_counts` keyed by `heart`, `fire`, `laugh`, and `thinking`, and the
caller's `viewer_reactions` array. Counts are exhaustive aggregates and do not
expose blocked actors or reaction rows. Both RPCs authenticate the caller and
recheck parent-review visibility; comment/reaction mutations remain RPC-only.

`create_track_review_with_optional_diary(...)` is the combined track-authoring
contract. It always creates a review and may atomically create a separately
visible manual Diary entry linked to that review. Review and Diary ratings are
independent snapshots; either may be unrated. The review is written after
the Diary so the optional review rating/Loved values become current track state, and any
late review/link failure rolls the whole transaction back.

Authored review RPCs require nonblank prose. A stars-only action belongs to
current subject state and creates no `music_reviews` or review-activity row.
`save_track_rating_with_optional_diary(...)` atomically writes an optional
manual Diary snapshot first and the required current track rating/Loved state
last, so a different historical Diary rating cannot overwrite the current
opinion. Legacy rating-only review rows remain stored for compatibility but
are excluded from owner/profile/following review pages and review statistics.

Review deletion is a soft delete. `delete_music_review(...)` also clears the
link from any owner Diary entry in the same transaction, preserving the Diary
snapshot without leaving a durable pointer to an invisible review.

Diary/profile reads use privacy-safe projection RPCs. Direct authenticated
selection from `listening_history_entries` excludes `review_id`, and its
Realtime publication uses the same redacted column list. The owner, profile,
and batched Activity Diary RPCs return a JSON track/profile projection and mask
the link unless the caller can currently view the linked review.
`list_profile_loved_tracks(...)` returns only `profile_id`,
`canonical_track_id`, `updated_at`, and a public `canonical_track` JSON object;
it does not expose the underlying private subject-state row. New profile pages
use `list_profile_loved_music(...)` for equally narrow song and album rows.
Profile selection also denies both directions of a block.

`list_following_activity(...)` keeps linked Review and Diary source events but
coalesces them at read time before keyset ordering/limit. A currently visible
Review wins; its linked Diary event becomes readable again if the Review later
becomes private or deleted. The narrow definer predicate used for this decision
returns only a boolean and does not re-expose the protected `review_id` column.

`social_notifications` stores recipient-owned follow, comment, and reaction
events with unread state. Database triggers create them atomically with the
social action, RLS hides events across blocks, and reaction notifications are
deduplicated per actor/object. `list_social_notifications(...)` provides stable
descending `(created_at, id)` keyset pages;
`count_unread_social_notifications()` supplies the exhaustive visible badge;
`mark_social_notifications_read(...)` is the only client mutation path and
does not mark currently block-hidden rows. Supabase Realtime refreshes the
newest inbox window without discarding already loaded older pages. Future APNs
delivery should consume these rows rather than duplicate notification logic.

Notification destination clients revalidate exact targets with RLS-filtered
array reads. Visible profiles, reviews, and lists return one row or an empty
terminal result. `get_listening_broadcast_snapshot(...)` additionally lets a
broadcast host reopen a stopped/expired notification with the immutable original
track/provider snapshot and conversation; nonhosts lose access when live consent
ends. Active feed queries remain live-only. A transport failure remains distinct
from a terminal empty result so clients do not consume an unread event merely
because the network failed.

`resolve_harmony_track(provider, provider_id, title, artist, ...)` resolves a provider catalog item to a canonical Harmony track before queue insertion. It is idempotent by provider and provider ID, so provider-specific search clients can contribute tracks even before a cross-provider matcher has added mappings for the other services.

`profile_album_subject_states` stores an owner's current Listened, default
half-star rating, Loved, and Want-to-listen relationship with a canonical album.
It is owner-readable under RLS and writable only through
`set_my_album_subject_state(...)`. `list_my_album_subject_states(...)` supplies
filtered keyset pages for first-class album shelves. Album detail obtains only
caller-visible review totals from `get_canonical_album_state_aggregate(...)`
and the fixed ten-bin histogram from
`list_canonical_album_rating_distribution(...)`;
individual state rows remain private. Review and playback-history writes never
mutate album state. A member Ratings or Loved projection is a separately
authorized narrow RPC result, never direct access to this owner-only table. The
full contract is in `../Docs/ALBUM_SUBJECT_STATE.md`.

## Queue RPC contract

Authenticated clients call `apply_queue_command` with:

```text
p_session_id        UUID
p_command_id        client-generated UUID idempotency key
p_expected_revision last known session queue_revision
p_type              add | move | remove | play | pause | skip
p_payload           JSON object
```

Payloads:

| Command | Payload |
| --- | --- |
| `add` | `{ "canonical_track_id": "UUID" }` |
| `move` | `{ "queue_item_id": "UUID", "position": 1024.0 }` |
| `remove` | `{ "queue_item_id": "UUID" }` |
| `play`, `pause` | Playback intent JSON, e.g. `{ "status": "playing", "queue_item_id": "UUID", "started_at": "ISO-8601" }` |

The RPC returns `{ status: "applied", revision }` or `{ status: "conflict", revision }`. Retrying an applied command with the same command ID is safe. The server verifies membership and role, locks the session, updates the materialized state, increments its revision, and inserts its immutable event in one transaction.

`skip_queue_item(session_id, command_id, expected_revision)` is the Conductor-only companion command. It atomically removes the canonical queue head, advances the revision, records a `skip` event, and leaves provider playback as a device-side effect. Both it and playback commands are rejected for `queue_only` sessions.

## Live smoke test

Run the disposable-user smoke test against the configured project with:

```bash
./supabase/tests/live_smoke.sh
```

Set `HARMONY_NODE_BINARY` to a Node.js 22+ executable to include the native
WebSocket assertion that proves a follower-graph insert is delivered through
Supabase Realtime. The database/RLS suite still runs when Node is unavailable.

It exercises anonymous authentication, social follow/block enforcement,
private profile defaults, authoritative member overview counts and relationship
states, accepted-only Followers/Following counts and keyset pages, pending and
mutual-edge behavior, viewer-relative row states, unified song/album Ratings
and Loved pagination, rating distributions, missing/blocked privacy, raw block
and viewer-bound helper execute denial, optional social Realtime delivery, session
creation/joining, provider-track canonicalization, member-role reads,
Conductor-only invite-permission updates, collaborator add/remove ownership,
queue-only playback rejection, Conductor-only reorder/playback/lifecycle
enforcement, revision conflicts, command idempotency, session ending, and
account cleanup. It reads the public project URL/key from the app plist and
never prints access tokens.

## Important notes

- Direct client writes to sessions, members, queue items, and events are intentionally revoked. Creation, joining, ending, leaving, and queue mutations use dedicated RPCs; invitation-policy changes need a dedicated Conductor-only RPC before exposing that control.
- Collaboration read policies call `is_session_member(session_id)`, a boolean security-definer helper bound to the caller's JWT identity. This avoids recursive `session_members` RLS evaluation without exposing another profile's membership.
- `provider_connections.encrypted_refresh_token` is never intended for client reads. Use Edge Functions or a service-role worker to write encrypted Spotify refresh tokens.
- The schema publishes session, queue, follower graph, listening activity, reviews, comments, and reactions for Supabase Realtime. Short-lived room membership uses Realtime Presence and social eavesdrop cards remain durable, expiring rows protected by RLS.
