# Reviews and listening journal design

**Decision date:** 2 August 2026  
**Status:** first-class Following / My Reviews / Ratings root and review foundations deployed

## Why this is a separate product surface

Reviews are an identity and discovery feature, not a control attached to live
playback. Hiding them inside Listen made the feature feel incidental and mixed
three different user jobs: seeing friends, sharing live activity, and keeping a
music diary. Harmony now gives Reviews its own primary tab while Listen keeps
followers, notifications, eavesdropping, and listening history.

## Research findings

Letterboxd's transferable strength is its separation of four concepts:

1. A low-friction consumption status (watched).
2. A dated, repeatable diary log.
3. A rating/review that expresses an opinion.
4. A Like that is independent of the numeric rating.

Its social layer then makes reviews, likes, comments, lists, and follower
activity discoverable without treating every historic import as a new post.
These behaviors are documented in the [Letterboxd FAQ](https://letterboxd.com/about/faq/),
[official app overview](https://letterboxd.com/apps/), and
[App Store listing](https://apps.apple.com/us/app/letterboxd/id1054271011).

Harmony adopts that information model, not Letterboxd's branding, colors,
icons, poster grid, or copy.

### Evidence from the actual Letterboxd product

This design was checked against Letterboxd's current official product pages,
not secondary mockups. Its [FAQ](https://letterboxd.com/about/faq/) separates
marking a film watched from logging a dated Diary entry; logging may include an
optional review, rating, Like, and tags. The same FAQ says Like and rating can
be used together or independently, describes rewatch entries, spoiler-tagged
reviews, follower activity, review comments, and member Likes/Profile pages.
Letterboxd's [official apps page](https://letterboxd.com/apps/) presents Explore,
Diary, and Social as separate jobs: members keep a diary while a following
feed shows what friends watch, like, list, and discuss. The current
[App Store listing](https://apps.apple.com/us/app/letterboxd/id1054271011)
confirms dated logs with ratings/reviews/tags, review comments, lists, member
profiles with Reviews and Diary entries, following activity, and statistics.

The product pattern Harmony transfers is therefore:

| Verified Letterboxd pattern | Harmony adaptation |
| --- | --- |
| Film page and review subject | Canonical track or canonical album, with authored provider snapshots retained |
| Ten-position half-star rating scale | 0.5–5.0 music rating |
| Like independent of rating | Loved affinity independent of score and social review reactions |
| Dated Diary log, optionally reviewed | Dated listen distinct from the current opinion |
| Rewatch flag | Relisten context on an individual manual listen |
| Optional review, tags, and spoiler metadata | Reviews keep spoiler metadata; manual listens accept music-context tags |
| Dedicated review detail with likes/comments | Review detail with reaction and comment thread |
| Member Reviews, Diary, and Likes surfaces | Member profile shelves for Reviews, Diary, and opt-in Loved music |
| Separate Followers and Following member pages, with profiles discoverable through those lists | Separate accepted-only graph pages whose rows open another Harmony member overview |
| Following activity feed | Durable, typed manual Diary and first-publication Review events |
| Review pages filter and sort authored opinions | Loaded owner reviews can be searched and scoped by Songs, Albums, or Loved, then sorted by date or rating |

The current public Letterboxd product also confirms several navigation and
interaction details that guide the next slices. The official iOS App Store
listing was checked on 3 August 2026 (version 4.12.3) in addition to the web
product and first-party help pages:

- Diary, Reviews, Ratings, Lists, Likes, Activity, and profile overview are
  distinct destinations, even though they refer to the same canonical film.
- Its composer is subject-first and permits a rating, Like, review, dated log,
  rewatch, tags, spoiler metadata, and audience to coexist without requiring
  every field.
- A review is independently addressable social content with reactions,
  comments, moderation, and later editing; it is not merely a Diary cell.
- Profile overview acts as an index into the deeper shelves and includes a
  rating distribution, recent reviews/activity, lists, favorites, tags, and
  network links.
- Followers and Following are separate member-profile destinations, and each
  listed identity is itself a route into another account. Harmony adopts this
  legible social-discovery path without copying Letterboxd's presentation or
  assuming anything about its internal graph implementation.
- Search spans subjects, reviews, lists, and people. Discovery is reinforced by
  understandable popular/highly-rated/friend activity paths rather than one
  opaque recommendation feed.

The current public film-detail experience was also inspected directly on
3 August 2026. Its information hierarchy places canonical subject metadata and
personal actions beside a ten-bucket rating distribution, then presents popular
reviews as independently addressable posts with author links, rating/Liked
state, comment counts, spoiler gates, and Like counts. Harmony now mirrors that
grammar in a music-native way: the Reviews root opens on follower Activity,
review detail links to the author's member profile, album detail owns the
canonical rating distribution and visible-review aggregate, and review bodies
remain hidden behind an explicit spoiler reveal. Community-wide popularity is
not claimed yet because Harmony currently has Only me and Followers audiences,
not a public-review audience or an abuse-resistant ranking system.

These points were verified against Letterboxd's current official
[FAQ](https://letterboxd.com/about/faq/),
[Welcome guide](https://letterboxd.com/welcome/),
[apps overview](https://letterboxd.com/apps/), and
[App Store listing](https://apps.apple.com/us/app/letterboxd/id1054271011).
The conclusions about Harmony's event-noise policy and music-specific layouts
are product-design inferences, not claims about Letterboxd internals.

### Current primary-source UX audit

This inventory was refreshed on 3 August 2026 against Letterboxd's public web
product and current first-party descriptions. It distinguishes observable
interface behavior from Harmony product decisions:

| Observable Letterboxd pattern | Primary evidence | Harmony consequence |
| --- | --- | --- |
| Watched status, a dated Diary log, a rating, a Like, and a written review are related but distinct actions | [FAQ: general use, watched vs logged, Like vs rating, historical ratings](https://letterboxd.com/about/faq/) | Keep Listened/current Rating/Loved, repeatable Diary listens, and authored Reviews as separate records and destinations. |
| The app's `+` flow can combine date, rating, review, tags, and Like, but rating is also available without a dated log | [Welcome guide](https://letterboxd.com/welcome/), [App Store feature list](https://apps.apple.com/us/app/letterboxd/id1054271011) | Keep Harmony's subject-first composer modular: no field other than a valid subject plus rating or prose is universally required; an optional dated listen remains a separate atomic record. |
| Diary is chronological and grouped by month/day, with rating, Like, rewatch, and review-link context | [Public Diary page](https://letterboxd.com/crew/diary/), [FAQ](https://letterboxd.com/about/faq/) | Add year/month grouping to Harmony Diary without merging it into Reviews or provider history. |
| Member Reviews and subject Reviews expose sort/filter controls such as recency, review activity, rating, unrated, rating range, and Diary year | [Public member Reviews page](https://letterboxd.com/shortcut/films/reviews/), [public subject Reviews page](https://letterboxd.com/film/liked/reviews/) | My Reviews should eventually filter on the server across the complete library; the first useful server contract is query + subject + Loved + score/range + year + sort. |
| Profile navigation gives Activity, Diary, Reviews, Lists, Likes, Tags, Network, and Stats independent destinations; overview summarizes recent/popular reviews and a ten-bucket rating distribution | [Public member profile](https://letterboxd.com/film_reviewer/), [Welcome guide](https://letterboxd.com/welcome/) | Keep Harmony's member overview as an index into separate shelves. Add favorites/tags/stats only as explicit future pages, not as unrelated cards inside Listen. |
| Review rows carry author, subject, watched/rewatched context, date, rating, Like count, and a spoiler gate; review detail supports Likes and comments | [Public subject Reviews](https://letterboxd.com/film/liked/reviews/), [Apps overview](https://letterboxd.com/apps/), [App Store feature list](https://apps.apple.com/us/app/letterboxd/id1054271011) | A Harmony review card is a compact route, while reactions, comments, spoiler reveal, edit/delete, report, author profile, and provider actions belong on review detail. |
| Activity shows followed members' watching, liking, listing, reviewing, and discussion; old bulk activity is throttled so it does not swamp followers | [Apps overview](https://letterboxd.com/apps/), [FAQ: following and Activity](https://letterboxd.com/about/faq/) | Publish only intentional Harmony Diary/Review/List events. Never turn every imported or automatic provider play into a follower post. |
| Reviews, lists, comments, and members have reporting/blocking paths backed by a community policy | [FAQ: blocking/reporting](https://letterboxd.com/about/faq/), [Community policy](https://letterboxd.com/legal/community-policy/) | Reporting and abuse triage are prerequisites for public review discovery or popularity ranking; blocking alone is insufficient. |

The App Store listing also confirms that search spans subjects, authored
content, and people; profile pages expose reviews, Diary, tags, stats, and more;
and activity can be filtered. These are useful discovery patterns, but they do
not imply that Harmony should expose private music activity or adopt
Letterboxd's public-by-default policy.

### Harmony first-class Reviews page contract

The primary Reviews tab owns durable music opinion. It must remain independent
from the Session controls and from Listen's ephemeral Eavesdrop/history jobs.

**Root information architecture**

1. **Following** — default, keyset-paginated written reviews from accepted
   follows. A compact card shows author, square artwork, song/album identity,
   optional half-star rating, Loved, spoiler state, publication context, and
   heart/comment totals. The entire card opens exact review detail.
2. **My Reviews** — the owner's authored library, independent of the bounded
   social feed. It supports Songs / Albums / Loved scope, text search, Newest /
   Highest / Lowest ordering, edit/delete, and explicit Load More. Until search
   moves server-side, the UI must say filters apply to loaded results.
3. **Ratings** — the owner's current song and album scores even when no prose
   review exists. It shows All / Songs / Albums and ten half-star buckets;
   selecting an item opens its canonical subject page.
4. **Write review** — a persistent top-level action available from every root
   shelf. Diary, Loved, Lists, Followers, and Following remain separate full
   destinations reachable from profile/Listen navigation rather than becoming
   small sections in the Reviews feed.

**Primary flows**

- **Compose:** choose Song or Album first; then independently set rating,
  Loved, prose, spoiler flag, and audience. A track may additionally create a
  dated Diary listen with its own date, Relisten, tags, historical rating, and
  audience. Publish is atomic when both objects are requested, and a failure
  retains every draft field.
- **Read and discuss:** open an exact review; reveal spoiler text only after
  consent; open the canonical subject or author profile; heart or comment if
  still authorized; paginate the thread; let comment author or review owner
  remove a comment; route notifications back to this durable review identity.
- **Manage:** the owner edits or soft-deletes from review detail. Editing the
  current opinion may update current subject state but never rewrites an older
  Diary rating snapshot.
- **Browse ratings:** render exhaustive owner totals and distribution; filter
  by subject kind; support rating-only state without manufacturing an empty
  social review.
- **Subject discovery:** canonical song/album detail combines the viewer's own
  state, provider-open actions, visible rating aggregate/distribution, and
  paginated visible written reviews. Popular/community ordering stays absent
  until reporting, rate limits, moderation operations, and an explainable rank
  policy exist.

**Emulate**

- strong separation between status, dated history, current score, affinity,
  prose, lists, and social activity;
- a fast subject-first composer with optional fields that can coexist;
- ten-position half-star ratings and an independent binary Loved signal;
- dedicated profile shelves, canonical subject pages, spoiler consent,
  addressable reviews, author navigation, discussion, filters, and stable
  pagination;
- low-noise follower activity driven by explicit authorship.

**Do not emulate**

- Letterboxd branding, colors, poster-grid composition, film terminology, or
  exact copy;
- public-by-default profiles/content—Harmony remains private by default and
  exposes Only me / Followers until a deliberate public launch;
- a hidden weighted-ranking formula or community popularity before Harmony has
  enough volume and anti-manipulation policy;
- subscriber-tier gates, ads, or statistics whose product value has not been
  established;
- feed posts for passive Spotify imports, every playback transition, queue
  reorder, or rating correction;
- provider IDs as social identity or any implication that Harmony streams the
  reviewed music.

**Completion evidence for this surface**

- UI tests prove the Reviews tab is first-class, the three shelves do not
  mutate one another, spoiler text is gated, and exact review/profile/subject
  routes work from compact cards and notifications.
- Unit tests prove optional-rating rules, half-star normalization, independent
  Loved/current/historical state, draft preservation, search-state isolation,
  and loaded-page filter disclosure.
- Hosted tests prove owner/follower/block visibility, atomic Review+Diary
  writes, no imported-play feed spam, pagination/cursor stability, exhaustive
  aggregates, child-content privacy, notification identity, and direct-DML
  denial.
- Physical-device testing is required only for provider open/play behavior;
  the Reviews data model and simulator flows do not depend on MusicKit access.

The information hierarchy matters as much as the fields. Harmony's Reviews
experience remains the fifth root tab, with its own composer, owner library,
Ratings shelf, and review-detail navigation. It must not regress into a small
Diary section inside Listen. Follower-review activity is the opening peer
shelf in that root. Listen continues to own ephemeral live listening and dated
listening history; Reviews owns authored music opinions, their discovery, and
their conversation.

### Staged adaptation roadmap

Stages are labeled explicitly so later discovery work is not mistaken for the
implemented private/follower product:

1. **Current:** first-class Reviews tab, follower review feed, song/album
   composer, rating/Loved/spoiler/audience controls, compact cards, review
   detail with reactions/comments, and manual dated track logs with Relisten,
   tags, and per-entry audience.
2. **Current:** owner editing for manual diary metadata and an optional link to
   the owner's opinion for the same canonical track.
3. **Current:** recent journal browsing with text search, All /
   Relistens / Linked opinions scopes, Newest / Oldest ordering, and stable
   owner-only pagination.
4. **Current backend foundation:** historical ratings can belong to individual
   Diary entries, while Listened, default rating, Loved, and Want to listen are
   independent owner/track state. A private Music shelf exposes those states
   with search, scopes, and stable pagination.
5. **Current:** a durable typed following feed and follower member profiles
   with independent Reviews, Diary, and opt-in Loved shelves. Imported provider
   history and Harmony-room playback never generate feed events.
6. **Current:** My Reviews is an auth-bound keyset-paginated owner library with
   exhaustive server average/count/Loved totals. Loaded pages support local
   title/artist/album/body search, Songs / Albums / Loved scopes, and Newest /
   Highest rated / Lowest rated ordering without competing with the bounded
   social-review cache.
7. **Current:** Ratings is a full shelf in the root Reviews page, backed by
   independent current song and album state rather than inferred from review
   rows. Its All / Songs / Albums scopes present half-star distributions and
   link to canonical subject pages. Canonical album pages combine private owner
   state with provider actions and RLS-filtered visible-review statistics.
8. **Current:** a track review can optionally create a separately visible,
   linked Diary entry in the same transaction. The Diary may copy the review
   rating, use a different historical rating, or remain unrated.
9. **Current:** follower review activity is the opening shelf of the dedicated
   Reviews root, beside My Reviews and Ratings, backed by a bounded keyset RPC.
10. **Current:** a Letterboxd-style member overview indexes five separate
    Reviews, Ratings, Diary, Loved, and Lists pages. Counts and relationship
    states come from one authoritative RPC; follower-visible current Ratings
    require a separate private-by-default owner choice.
11. **Current:** year/month Diary grouping and exhaustive server-side filtering
    for query, Relistens / Linked opinions scopes, and Newest / Oldest paging.
12. **After moderation and ranking policy:** popular/community discovery,
   shareable lists/collections, and listening statistics/year summaries.

This order emulates Letterboxd's durable separation of diary, opinion,
affinity, and social activity without claiming that Harmony's later discovery,
tags, lists, or stats already exist.

## Harmony model

| Concept | Harmony representation | Behavior |
| --- | --- | --- |
| Playing now | queue/provider playback | ephemeral; not automatically a social post |
| Listening journal | `listening_history_entries` | dated and repeatable; manual entries may carry Relisten/tags and a historical rating, while provider imports are deduplicated |
| Opinion | `music_reviews` | independently addressable writing with an optional 0.5–5.0 half-star rating and Loved snapshot; rating-only legacy/adaptation records remain valid |
| Track state | `profile_track_subject_states` | authoritative private current Listened, default rating, Loved, and Want to listen state |
| Album state | `profile_album_subject_states` | authoritative private current Listened, default rating, Loved, and Want to listen state for a canonical release |
| Review affinity snapshot | `music_reviews.is_loved` | the Loved value submitted with that review; saving a canonical track or album review also updates its current subject state |
| Spoiler disclosure | `music_reviews.contains_spoilers` | author-controlled metadata; clients conceal the body until the reader reveals it |
| Community reaction | `review_reactions` | another listener reacting to a published review |

The distinction between affinity and reaction is important. “Loved” describes
the review author's relationship to the music. A heart on a review describes a
reader's response to that review.

## First implementation

The fifth iOS tab is a focused Reviews page with three peer shelves:

- **Following** contains paginated written reviews from approved followed
  accounts and is the default landing shelf.
- **My Reviews** contains the owner's published song and album opinions.
- **Ratings** contains the owner's current song and album ratings independently
  of review authorship, with All / Songs / Albums scopes and ten-bucket
  half-star distributions.

The top-right **Write review** action opens the subject-first composer from
either shelf. Review composition is modal so the selected shelf and scroll
position survive dismissal. It begins unrated; **Add a rating** reveals the
half-star control. At least a rating or nonblank written body is required, and
Loved remains independent of the score. Unrated reviews stay in Reviews but do
not appear as a score in Ratings or rating distributions. Diary, Activity, Music shelf, and
Lists are separate full-page destinations under Listen rather than sections in
the Reviews page.

### Implemented dedicated-page information architecture

The Reviews root will have three peer destinations rather than embedding the
feature in the listening-history screen:

1. **Following** is the default social review stream. Each card shows the
   reviewer, canonical song/album identity, authored rating, Loved state,
   review excerpt or spoiler gate, relative publication time, and reaction /
   comment affordances. It contains review publications only; Diary and list
   events remain in the broader following Activity destination.
2. **My Reviews** is the author's paginated library, with search, Songs /
   Albums / Loved scopes, sorting, editing, deletion, and exact review-detail
   navigation.
3. **Ratings** is the private current-opinion library for songs and albums,
   including the half-star distribution. A rating does not require prose and
   does not become a social review by itself.

Rating-only input writes track/album subject state and appears only in Ratings.
For a track it may atomically create a separate Diary snapshot without creating
a review. **My Reviews** and **Following** require nonblank authored text, so
every row there is a real, commentable review rather than an empty social post.

The compose action remains available from every destination. Selecting music
comes first, then the author may independently add a half-star rating, Loved
state, prose, spoiler metadata, and audience. For tracks, **Also add to Diary**
may create a dated historical listen in the same transaction, but the result
is still two domain records with independent ratings and audiences.

This copies Letterboxd's interaction grammar without copying its visual brand.
Harmony uses square music artwork, provider-neutral song/album identity, its
own typography and colors, and music-specific language such as Listened and
Relisten. Community-wide popular reviews remain deferred until public audience,
reporting/moderation, rate limits, and an explainable ranking policy exist.

Harmony exposes one active authored review per member and canonical song or
album. The author edits that opinion in place while Diary listens remain
repeatable. Migration 062 enforces this with partial unique indexes and a
serialized insert guard that returns stable `music_review_already_exists`
conflicts. Deployment aborts rather than choosing among any pre-existing
duplicates, so authored writing is never silently deleted. Soft-deleting a
review releases the subject for a later replacement, while the old durable row
remains. `get_my_active_music_review(...)` lets a subject-first composer route
directly to Edit without relying on whichever review pages happen to be loaded.
The iOS composer performs that exact lookup whenever a song or album is chosen,
then prepopulates the server's rating, Loved, spoiler, prose, and audience values
and changes the primary action to **Save changes**. Editing never offers the
Diary opt-in because an existing authored review and a new listening event are
separate operations. Lookup failures are retryable and keep publication disabled
until uniqueness is known. Concurrent selections are safe: repository reads may
finish in either order, while a per-selection request token permits only the
newest response to update the draft. If another device publishes between lookup
and insert, the stable `PT409` conflict triggers one exact lookup and transitions
the same composer into Edit instead of losing the draft or showing a generic
failure.

### Implemented member-profile information architecture

A member profile is an overview and navigation index, not a combined feed.
The overview presents identity, the exact incoming and outgoing relationship
state, and authoritative counts for content this viewer may currently open.
It then routes to five peer pages:

- **Reviews** contains that member's currently visible written song and album
  reviews. Rating-only state is never manufactured into a review row.
- **Ratings** contains current song and album ratings only when the owner is
  viewing their own profile or has independently enabled Ratings for accepted
  followers.
- **Diary** contains repeatable, dated manual listens whose per-entry audience
  admits the viewer.
- **Loved** combines current Loved songs and albums under the existing
  private-by-default shelf audience.
- **Lists** contains currently visible authored collections and keeps list
  discussion in the list detail destination.

These are full destinations rather than miniature sections inside Listen or
one eagerly loaded profile payload. The overview count RPC is exhaustive and
viewer-relative. Each collection then pages its own typed data, so loading one
shelf cannot truncate another or imply that a loaded page is a total.

The overview also has separate **Followers** and **Following** network links,
matching the navigational pattern verified in Letterboxd's current member
profiles and first-party [FAQ](https://letterboxd.com/about/faq/). Harmony
adapts the concept to its request/accept privacy model:
these pages contain accepted relationships only. Pending requests remain in
Connections management, and mutually following members correctly appear in
both lists. Opening a row navigates to that person's member overview, so users
can find accounts through a comprehensible graph rather than only through the
global account search.

Current Ratings remain authoritative owner subject state. Migration 058 adds
`rating_visibility` as a distinct Only me / Followers decision with **Only
me** as the database default. Review visibility, Diary visibility, Loved shelf
visibility, and Ratings visibility are independent: publishing a written
review does not publish the owner's full Ratings shelf, and publishing Ratings
does not reveal Listened, Loved, or Want-to-listen flags. Viewer-facing
profile-rating rows contain only canonical subject identity, the half-star
rating, its update cursor, and exact provider mappings required to open the
subject.

The combined Ratings and Loved pages use the stable descending cursor
`(updated_at, subject_kind, subject_id)`. Scope (`all`, `track`, or `album`) is
applied before the limit, every cursor component is required together, and a
scoped continuation must carry the same subject kind. The Ratings overview
uses a fixed ten-bucket distribution with an exhaustive total and average; a
private shelf returns no rows rather than leaking its size. Missing profiles
and either direction of a block share the same unavailable response, so the
profile API is not an account-existence oracle.

Migration `202608030059_member_profile_social_graph.sql` adds authoritative
`follower_count` and `following_count` fields to
`get_member_profile_overview` and introduces
`list_member_profile_connections(profile_id, direction,
after_display_name, after_id, limit)`. The direction is `followers` or
`following`; edges must be accepted; and ascending
`lower(display_name), profile_id` ordering supplies the paired keyset cursor.
Both the overview totals and the list filter out graph members blocked in
either direction with the current viewer. Missing and blocked graph owners use
the same neutral `profile unavailable` response.

Migration `202608030060_member_profile_overview_table_return.sql` re-expresses
the extended overview as an explicit one-row table result. This keeps the
Letterboxd-style counts unchanged while avoiding named-composite coercion at
the hosted PostgREST boundary.

Graph rows return only profile identity plus incoming/outgoing follow state
relative to the viewer. Consequently row actions remain correct even when the
viewer is browsing someone else's network: Follow, Follow back, cancel a
request, unfollow, Accept/Decline, remove a follower, and Block are determined
from the viewer's edges, not inferred from list membership. Relationship
mutations refresh cached overview totals and loaded graph pages. Social
Realtime invalidates visited profiles and repopulates the graph directions
that were already open; a local block also evicts that identity from every
cached graph immediately.

The same migration hardens block privacy. Client roles can execute neither the
raw `social_accounts_are_blocked(left, right)` helper nor the viewer-bound
helper, so neither arbitrary account pairs nor missing-versus-blocked targets
can be probed through RPC. RLS calls the non-exposed
`private.viewer_social_account_is_blocked(profile_id)` helper, while trusted
security-definer routines may still compare the two accounts required by their
operation.

Letterboxd's current composer also exposes Draft and more granular audience
choices. Harmony will not overload Only me as a draft. A later draft slice must
add an explicit lifecycle (`draft` / `published`), keep drafts owner-only and
out of activity/statistics, and set a stable first-publication timestamp.

For a track review, **Also add to Diary** expands the same composer with date,
Relisten, tags, Diary rating, and a separate Diary audience. This is one user
action but remains two domain records. `create_track_review_with_optional_diary`
creates the optional historical listen first, creates the review second so its
optional rating/Loved values remain the current subject state, then links the records.
An unrated review intentionally clears the subject's current rating while the
Diary may independently copy no rating or retain a custom historical score.
Any validation or persistence failure rolls back both records and their
activity/state side effects. Album reviews do not show the Diary option because
Harmony has not yet defined what a dated album listen means.

Migration 038 introduces canonical album release identity and exact provider
mappings. Migration 039 adds a separate owner album-state record and a
caller-visible review aggregate contract. Migration 040 makes an album review
update current Listened/default-rating/Loved/Want state while retaining every
review's authored snapshot, and backfills the newest active canonical album
review per owner/release. Provider snapshots are never merged by title or artist;
cross-provider identity requires trusted UPC/EAN evidence. See
`CANONICAL_ALBUMS.md` and `ALBUM_SUBJECT_STATE.md` for the authority contracts.

### Activity-volume policy for music

Letterboxd's manually logged films are low-frequency enough to appear as
individual feed events. Automatic music listening can produce hundreds of
tracks per day, so Harmony does not copy that emission rule literally. Durable
activity is reserved for first-publication reviews and lists, intentional
manual Diary logs, live/eavesdrop starts, and later session summaries. Provider
history imports, automatic track transitions, rating corrections, reorders,
and audience edits stay silent. Rapid live/reaction updates will be grouped
before broader discovery ships.

### Review browsing and ratings summary

**Reviews → Reviews** now treats a member's opinions as a browsable catalog,
not a chronological text dump. `list_my_music_reviews` provides stable keyset
pagination independent of followed members' activity, while
`get_my_music_review_stats` reports exhaustive active-review count, average,
and Loved count. Search folds case and
diacritics and matches subject title, artist, album, or review body. Scope is
**All**, **Songs**, **Albums**, or **Loved**; sort is **Newest**, **Highest
rated**, or **Lowest rated**, with creation time breaking rating ties.

`ReviewBrowseFilter` owns the three controls and `browseMusicReviews` remains a
pure client transformation, covered by unit tests. Filters describe the owner
pages loaded so far; **Load older reviews** advances the stable cursor. The
summary is exhaustive even before every page is loaded. Exhaustive server-side
filtered search remains a later slice.

## Implemented manual music-diary slice

### Interaction and ownership

Manual diary authoring lives in **Listen → Diary → Log a listen**.
**Log a listen** opens a
track-only composer with:

1. a song selected through the isolated Reviews catalog search;
2. **Listened on**, limited by the client to today or an earlier date;
3. an independent **Relisten** flag;
4. comma-separated tags; and
5. an explicit Only me/Followers audience copied from the history default when
   the composer opens.

`DiaryEntryDraft` owns all pending values. It trims and lowercases tags,
removes blanks, and stably deduplicates repeated values before submission.
The client and database both limit entries to ten tags of at most thirty
characters each. Save stays disabled without a song or while tag validation
fails. A failed `createDiaryEntry(...) -> Bool` keeps the sheet and authored
draft intact; only confirmed persistence dismisses it.

Quick logging the current track remains available as a separate action. It is
intentionally low friction and does not silently infer Relisten or tags.

### Persistence and invariants

Migration `202608020025_music_diary_entries.sql` extends
`listening_history_entries` with `is_relisten` and `tags`. The selected calendar
date is stored in the existing `played_at` timestamp; no second diary-date
column exists. The migration replaces `record_listening_history` with one
signature, retaining defaults for the new trailing `p_is_relisten` and
`p_tags` inputs so existing named-parameter callers remain compatible.
Migration 028 later adds optional trailing `p_rating` without changing those
named calls.

The RPC rejects future manual timestamps, normalizes tags again on the server,
and allows Relisten/nonempty tags only when `source = 'manual'`. Harmony-room
and provider-import writes explicitly submit `false` and an empty tag array.
Manual repeats are allowed; the existing provider-import deduplication index
continues to apply only to imported provider history.

### Local edit and opinion-link slice

Each owner-visible manual row now has an accessible **Edit journal entry**
action. Harmony-room and provider-import rows remain immutable in this editor.
The track is also fixed: editing changes only Listened on, Relisten, tags,
audience, and an optional Linked opinion. Creation intentionally remains a
quick log without a Linked opinion control; the author may link it afterward.

The editor is seeded from the persisted row, including its existing link. It
shows **No linked opinion** plus only the owner's active track reviews whose
canonical track ID exactly matches the diary entry. Save calls
`updateDiaryEntry(...) -> Bool`; invalid input or a failed request leaves the
sheet and all edited values intact. A successful refresh and dismiss occur
only after server confirmation.

Manual journal rows render their calendar date without a misleading time;
imported and Harmony-room history retains full timestamps. For submission,
today maps to the current instant so it cannot be rejected as a future time,
while an earlier selected day maps to local noon to avoid crossing the chosen
calendar boundary during UTC conversion.

Migration `202608030026_edit_music_diary_entries.sql` adds nullable
`review_id` with `ON DELETE SET NULL`, so deleting an opinion unlinks the log
without deleting either record. The owner-only `update_listening_diary_entry`
RPC permits only manual entries and reuses the existing future-date and tag
rules. A non-null review must be owned by the same caller, undeleted, a track
review, and about the same track. The server compares canonical IDs when
available and falls back to provider identity for legacy rows where both sides
provide it. Passing null explicitly unlinks the opinion. RLS and read
visibility remain unchanged and independent for the two records.

The migration is deployed to the linked Supabase project. A diary entry still
never creates or updates `music_reviews`, enqueues its track, or starts
playback.

### Journal browsing and pagination slice

**Diary** now browses the owner's manual diary independently of the
follower listening-history feed. Search matches title, artist, album, or tags
after case- and diacritic-insensitive folding. The scope control offers **All**,
**Relistens**, and **Linked opinions**; ordering offers **Newest** and
**Oldest**. Filters run on the server before limits, and timestamp ties use the
stable UUID tiebreaker in either direction. A filtered empty state therefore
represents the complete matching result. Oldest paging exposes **Load newer
entries**; newest paging exposes **Load older entries**. Filtered results use a
dedicated `journalBrowseEntries` cache so other Diary consumers retain the
general `journalEntries` cache. Stale responses are rejected after a filter
change, and failures preserve rows and expose retry.

The view groups loaded results by the device's local calendar month and year.
Stored instants remain unchanged; only section presentation uses
`Calendar.current`, so an entry near a UTC month boundary appears in the
month the listener sees locally. Newest / Oldest order is preserved across
sections and within each section.

Migration `202608030027_paginated_music_diary.sql` adds the auth-bound
`list_my_listening_diary` RPC and a partial
`(profile_id, played_at DESC, id DESC) WHERE source = 'manual'` index. Pages
use the `(played_at, id)` pair as a keyset cursor, so identical timestamps do
not produce gaps or duplicates. The app requests 51 rows, displays 50, and
uses the extra row only to determine whether another page exists. The RPC
accepts 1–100 rows, requires both cursor parts or neither, and returns only the
authenticated owner's manual rows under existing RLS.

Migration 027 remains the general owner Diary page contract. Migration
`20261128080000_diary_calendar_browsing.sql` adds the owner-only
`search_my_listening_diary_v2` contract for query/scope/sort before pagination,
with bidirectional `(played_at, id)` keyset paging and literal,
case/diacritic-insensitive metadata/tag search. It does not accept another
profile ID and leaves the legacy page/search RPCs intact.

### Independent track state and historical ratings foundation

Migration `202608030028_track_subject_state.sql` is deployed. It adds an
optional half-step `rating` snapshot to manual Diary rows and introduces
`profile_track_subject_states`, keyed by owner and canonical track. That state
holds undated Listened, default rating, Loved, and Want to listen without
requiring a review. Existing active track reviews seed the initial state.
Saving a track review updates current state while old Diary and review rows
retain their own authored snapshots.

History writes mark the track Listened and clear Want to listen. A manual Diary
rating becomes the current default through a database trigger, while earlier
Diary rows preserve their own value. `set_listening_diary_rating` updates or
clears one owned manual entry; `set_my_track_subject_state` replaces the
caller's private state and rejects clearing Listened while history or an active
track review still exists. Direct client mutation is revoked and owner-only RLS
protects reads. Track review creation/editing marks Listened, clears Want to
listen, and makes the submitted rating/Loved the current track state. Album
reviews do not have a canonical track relationship and therefore do not mutate
track state; canonical album reviews apply the equivalent transition to their
album state.

Hosted smoke covers half-step validation, owner isolation, foreign-entry
rejection, state synchronization, independent Loved/Want-to-listen behavior,
and the guarantee that later current-state or review edits do not mutate older
Diary rating snapshots.

Migration `202608030029_atomic_diary_rating_update.sql` adds
`update_listening_diary_entry_with_rating`, keeping the older update RPC for
installed-client compatibility. The new RPC updates date, audience, Relisten,
tags, linked opinion, and nullable historical rating in one transaction. A bad
rating or incompatible review link rolls back every field.

The iOS Diary composer and editor now expose an optional **Rate this listen**
control. An unrated log remains `nil` with a disabled scale; enabling it starts
at 4.0 and uses the same half-star picker as reviews. Journal rows display only ratings actually
stored on that listen. Swift also decodes/caches the new private track state,
and the owner subject-detail UI edits Loved/Listened/Want-to-listen/current
rating without rewriting historical Diary rows.

### Owner Music shelf

Listen now links to a dedicated **Music shelf**. It is not another
Diary list: each canonical track appears once with its current Listened, Loved,
Want-to-listen, and default-rating state. All, Loved, Want to listen, Rated,
and Listened scopes sit alongside local title/artist/album search. Rows show
artwork and compact state badges, while filtered-empty copy distinguishes “no
match in loaded pages” from an empty account.

Migration `202608030030_paginated_track_subject_states.sql` deploys the
owner-only `list_my_track_subject_states` RPC. It uses the stable
`(updated_at DESC, canonical_track_id DESC)` cursor, requires both cursor
parts, limits pages to 1–100, and is backed by a matching owner-first index.
The app requests 51 rows, displays 50, and exposes Load more when the sentinel
exists. Search and scopes intentionally apply to loaded pages, as in Diary.
Hosted smoke covers owner isolation, continuation, partial-cursor rejection,
and the page-size cap.

### Owner track detail and state invariants

Selecting a Music shelf row opens a first-class canonical-track page. Its
identity is the canonical UUID carried by `RemoteCatalogTrack`; it never
round-trips through title/artist matching. The page keeps a value-typed draft
for Listened, current rating, Loved, and Want to listen, normalizes Rating →
Listened and Listened → not Want before submission, and changes its cache only
after the server accepts the complete replacement. Failed saves retain the
draft for retry. Loaded owner Diary entries and reviews for the track appear as
separate sections so historical occurrences remain distinct from current
state.

Canonical resolution outside the page follows the same identity rule. A known
canonical UUID is authoritative; unequal known UUIDs never merge merely because
their display metadata matches. Provider identity and ISRC precede a guarded
album-and-duration fallback, preserving studio/live/remaster distinctions.

Migrations 032–034 remove all-empty state rows (including legacy rows), sync
track-review create/edit into current state, and serialize direct state,
history, and review writers with the same owner/track advisory lock. Clearing
Listened is rejected while any history or active track review still proves the
relationship; deleting a review does not roll current state backward. Direct
current-state changes never rewrite a historical Diary or review snapshot.

Migration 040 applies the same model to canonical albums. An active album
review insert or rating/Loved edit marks Listened, clears Want to listen, and
makes the submitted rating/Loved current. It shares the setter's owner/album
advisory lock, and the setter rejects clearing Listened while an active album
review exists. Deleting a review does not roll state backward. Existing album
reviews are backfilled from the most recently updated active review per
owner/release. Album aggregates reduce the caller-visible review set to its
newest active row per profile, so multiple historical opinions from one member
do not overweight the community rating.

This behavior is based on Letterboxd's official
[FAQ](https://letterboxd.com/about/faq/), which says a rating saved with a
diary entry/review becomes the default film rating without rewriting ratings
on older entries, and that watched/logged/reviewed/rated films leave Watchlist.
The [Welcome guide](https://letterboxd.com/welcome/) independently describes
moving watched or logged films from Watchlist. Harmony carries over that
current-state-versus-snapshot rule for albums; it does not infer full-album
listening from individual track playback.

Album review creation remains available on Spotify/Apple catalog results in
Add music. The server migration `202608020023_review_affinity.sql` adds the
affinity field and updates owner-authorized create/edit RPCs.

The Reviews composer has its own subject-picker sheet. It selects a song or
album without adding it to a party queue, starting playback, or writing a
listening-history entry. Picker searches own their results independently of
Add music, present separate Songs and Albums modes, and expose an explicit
creation audience that is captured in the review draft.

## Implemented subject-picker slice

### Goal and interaction

The composer no longer requires a user to add music to a party queue merely to
write an opinion. **Choose a song or album** opens `ReviewSubjectPicker`, a
sheet with a debounced search field and a Songs/Albums segmented control:

1. Search only connected catalogs after a short debounce, keeping the results
   local to this picker.
2. Songs displays selectable `HarmonyTrack` rows.
3. Albums derives `ReviewableAlbum` rows from the returned tracks and
   deduplicates by `(provider, provider album ID)`. Title or artist differences
   do not split the same provider album, while identical IDs from different
   providers remain distinct records.
4. A selected album preserves its provider, provider album ID, title, artist,
   artwork, and safe deep link.
5. The author sets half-star rating, optional body, Loved, spoiler disclosure,
   and audience, then saves.
   Selecting media never adds it to the room queue, starts playback, or creates
   a listening-journal entry.

### Implemented state ownership and cancellation

The implemented ownership is:

| Owner | State / responsibility |
| --- | --- |
| `ReviewsView` | picker presentation, one `ReviewDraft`, and edit form state |
| `ReviewSubjectPicker` | local query, selected Songs/Albums mode, debounce task, and album derivation |
| `HarmonySessionStore` | provider connection state plus purpose-keyed results/loading/message and request tokens for `.addMusic` and `.reviews` |
| Repository/providers | Spotify Edge Function or future MusicKit search, then canonical/provider resolution |

`ReviewDraftSubject` remains a small enum:

```text
track(HarmonyTrack) | album(ReviewableAlbum)
```

Selecting a subject returns it through a closure and dismisses the picker. It
performs no database write. The picker calls
`searchCatalog(query:purpose: .reviews)` and reads only
`catalogSearchState(for: .reviews)`. Add music continues through `.addMusic`
and its compatibility accessors. Each purpose has an independent request UUID,
so an older provider response is discarded without changing the other
surface's results, loading indicator, or message.

### Persistence routing

The media picker needs no new table or migration. The existing endpoints are
the authority:

| Draft subject | Store/repository call | Server identity |
| --- | --- | --- |
| Track | `publishTrackReview` → `createTrackReview` → `create_music_review` | `canonical_track_id`; repository resolves it if necessary |
| Album | `publishAlbumReview` → `createAlbumReview` → `create_music_review` | server-resolved `canonical_album_id` from exact provider identity; trusted ingestion may merge by UPC/EAN |

`ReviewsView` performs the small subject switch and calls the
appropriate store method. The store methods apply the existing
`isPublishingMusicReview` guard, refresh review lists on success, and return
`Bool`. The composer replaces its draft only when that result is true, so a
failed request preserves subject, rating, body, Loved, spoiler disclosure, and
audience. It does not dismiss the Reviews tab or discard picker context after
failure.

### Loved, journal, and privacy semantics

Loved is `music_reviews.is_loved`, the review author’s affinity flag. It is
not `review_reactions.kind = 'heart'`, it does not create a notification, and
it does not assert that the author played the media today. It can be true at
any valid rating and remains editable with the review. A reader’s heart stays
a separate reaction to the post.

Spoiler disclosure is stored independently as
`music_reviews.contains_spoilers`. Only the review author can set or change it,
through the same owner-authorized create/update RPCs used for the rest of the
review. The flag does not change visibility or RLS: an authorized reader may
fetch it, but a conforming client must hide the review body by default and
require an explicit reveal. Ratings, Loved, subject metadata, comments, and
reactions are not classified as spoiler text and remain visible. Revealing is
local presentation state and is never persisted as consent for later reviews.

The database column and RPC parameters predate this UI slice, so no new
migration is required. The iOS repository now decodes `contains_spoilers` and
accepts `containsSpoilers` on track/album creation and owner edits. The review
composer and owner edit form expose the author-facing toggle, and cards require
an explicit per-review reveal before rendering a flagged body.

For a newly created review, the composer seeds `ReviewDraft.visibility` from
`reviewsSocialVisibility` when the draft opens, then exposes Only me/Followers
in the creation form. Submission uses that draft value—not a later read of the
global profile setting—so changing Social privacy while the composer is open
cannot silently widen or narrow the review's audience. Existing reviews expose
the same owner-only edit audience picker. In all cases, saved review visibility
controls both the body and Loved marker; RLS and `can_view_social` deny blocked
viewers and viewers outside that audience. The picker never exposes provider
tokens, library contents, raw playback state, or another person’s catalog.
Choosing music is an intent to author a review, not consent to create a
live-presence or history record.

### Errors and recovery

| Condition | Picker/composer behavior |
| --- | --- |
| Empty query or no results | use the store's catalog/empty result presentation; do not submit without a selected/current subject |
| No provider / MusicKit unavailable | store provides existing catalog connection guidance; no picker-specific navigation yet |
| Spotify reauthorization or transient error | display the picker-local provider message and retain the current Reviews composer and search context |
| Album lacks required provider metadata | no album button is offered when `reviewableAlbum` is absent; server validation remains final authority |
| Canonical resolution/RPC/RLS error | store returns `false`, keeps every `ReviewDraft` field, and supplies `collaborationMessage` |
| Success | refresh lists and reset the creation draft from the current default audience |

### Tests for the implemented slice

| Layer | Required coverage |
| --- | --- |
| Unit | search-state isolation; album identity dedupe; audience snapshot; half-star bounds; Loved independence; `Bool` failure preserves every draft field; subject selection has no queue/history mutation |
| Repository | track call contains canonical/provider mapping; album call preserves provider metadata; no direct table write is introduced |
| UI | fifth tab opens; Choose music opens picker; per-result Review song/Review album actions; selected subject appears in composer; cancel preserves no write; error preserves draft; success appears in My reviews |
| Backend smoke | both subject kinds respect owner-only edit/delete, follower/private visibility, and block enforcement |

The live backend smoke also creates a follower review with
`p_contains_spoilers = true`, verifies that an authorized follower reads the
flag, edits the same review as its author with the flag set to `false`, and
verifies that the cleared value persists. Its existing non-owner update check
continues to prove that another viewer cannot change spoiler metadata.

## Implemented review detail flow

Activity and Reviews shelves now render compact `ReviewCard` summaries.
Each summary shows author, rating, Loved, media, a three-line non-spoiler
preview (or spoiler warning), reaction/comment counts, and date. Its
`NavigationLink` opens `ReviewDetailView`, where the full review, provider
link, heart action, comment thread/composer, and owner actions live. This keeps
conversation controls out of the scrolling feed while giving each opinion a
first-class destination.

The detail view is keyed by review ID and uses the navigation-time review only
as a fallback. Collection queries return the parent plus maintained exhaustive
heart/comment counters, not embedded child arrays. Opening detail loads the
newest 50 visible comments and a viewer-specific heart summary into a dedicated
ID-keyed cache. “Load older comments” uses descending `(created_at, id)` keyset
pagination, so large conversations remain bounded and deterministic. Successful
mutations and Realtime child events refresh the first page and engagement state;
notification navigation still targets the exact durable review UUID. Spoiler
reveal is per-page `@State` and defaults to concealed on every new navigation.

The maintained heart/comment counters are global review aggregates rather than
viewer-relative totals. Blocking removes that profile's child comments and
reactions from the reader's RLS-filtered pages, but does not rewrite the shared
parent counters. The visible thread can therefore contain fewer rows than its
aggregate metadata without exposing the blocked author's identity or text.
Required nested author profiles remain nonoptional in Swift because blocked
child rows are eliminated before PostgREST performs the profile embed.

Review mutation helpers return `Bool`. Create/edit forms and the comment
composer clear or dismiss only after success, preserving authored text when a
network, validation, or RLS error occurs. Deletion navigates back only after
the backend confirms it. Owner authorization remains enforced by the RPCs/RLS,
not by the presence of SwiftUI menus.

## Picker and creation-draft invariants

`ReviewSubjectPicker` owns local query, result mode, and debounce cancellation.
`HarmonySessionStore` owns `CatalogSearchState` and a request token separately
for `.addMusic` and `.reviews`; a search or reset changes only its requested
purpose. That prevents the two surfaces from racing while keeping provider
connection and merge logic centralized. The Albums mode deduplicates by
provider plus provider album ID and only permits provider-identified albums
with a non-empty title.

Creation state is represented by one `ReviewDraft` value:

```text
subject: track(HarmonyTrack) | album(ReviewableAlbum)
rating: Double?                // nil or 0.5...5.0, half-star increment
body: String
isLoved: Bool
visibility: SocialVisibilityOption
```

The draft snapshots `reviewsSocialVisibility` when the composer opens,
displays Only me/Followers in the creation form, and retains that value through
submission. A simultaneous Connections change must not silently alter an open
draft. Provider-specific failures retain the existing local search results and
the entire authored draft. Only confirmed publication resets it.

## Subsequent review-specific slices

1. Expand the implemented detail page with additional reaction choices and
   reporting. Comment-author/review-owner deletion and exact review routing
   from comment/reaction notifications are implemented.
2. Add Collections and optional profile favorites; Reviews, Diary, and Loved
   member shelves are implemented.
3. Extend dated-log context with structured first-listen/live/setting fields
   without requiring them for a quick log.
4. Move journal search/scope filters server-side if product requirements call
   for exhaustive results across unloaded pages.
5. Add discovery only after report/block/moderation and ranking policies are
   defined; bulk history imports should not flood follower activity.

## Typed following activity and member profiles

Migration `202608030031_social_activity_and_profile_shelves.sql` makes the
social journal durable. `social_activity_events` is an append-only index of a
manual Diary log or the first publication of a Review. It stores the actor,
kind, referenced object ID, and publication cursor; the object itself remains
the source of truth. Feed reads therefore apply the object's current audience,
deletion state, accepted-follow relationship, and blocks. Making an item
private or deleting it removes it from readers immediately, while making it
visible again does not manufacture a second event.

Only intentional manual logs and reviews enter the feed. Provider imports,
Harmony-room history, historical backfills, subject-state changes, and review
edits do not create activity. This preserves Letterboxd's distinction between
recording a back catalog and deliberately publishing current activity.

The Reviews tab's **Activity** shelf renders typed Review, Diary, and List
cards. A segmented **All / Reviews / Diary / Lists** filter changes only the
loaded presentation; the raw feed order and keyset cursor remain untouched, so
Load More can reveal a later match. Actor identity navigates to a member
profile overview with five independent destinations: **Reviews**, **Ratings**,
**Diary**, **Loved**, and **Lists**. Each destination has its own loading,
error, empty, and keyset-pagination state, keyed by profile ID so navigating
between members cannot mix results. Profile reads never populate the signed-in
owner's editable caches.

Review and Diary visibility continue to belong to each object. Loved is an
aggregate profile shelf and is separately opt-in through Connections using
`profile_social_settings.shelf_visibility`; it defaults to Only me and can be
shared with accepted followers. Ratings use the independent
`rating_visibility` setting and the same safe default. Authenticated account
discovery does not grant access to either shelf or to any social content.

Linked review navigation follows the stricter of the two objects' current
permissions. A visible Diary entry carries `review_id` only when that same
viewer may read the active linked review; private, deleted, or newly blocked
reviews appear as ordinary unlinked Diary entries. This rule is enforced in
the profile and batched Activity RPCs, not inferred by SwiftUI. The base history
table and its Realtime payload omit `review_id`, preventing UUID disclosure
through an alternate read path. Owner Diary, member Diary, and Following
Activity all use the same ID-keyed review destination when the safe link exists.

Loved shelves are deliberately narrow projections of public music metadata and
cursor fields. Private Listened, Want-to-listen, default-rating, and other
subject-state values never cross the profile boundary merely because Loved is
shared.

A combined **Review + Add to Diary** publish action creates both durable
records, but Following Activity presents one Review card while both objects are
visible. Coalescing occurs in the feed RPC before ordering and limiting, not in
Swift and not by deleting either source event. If the Review later becomes
private or is deleted, a still-shared Diary card reappears at its original
activity position. Independent same-track Review and Diary actions remain two
cards.
