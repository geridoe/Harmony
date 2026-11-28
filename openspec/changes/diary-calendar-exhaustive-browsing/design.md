# Design

## Context

The current `ListeningDiaryView` loads 50-row pages. The store sends the text
query to `search_listening_diary`, which supports a timestamp/id cursor only in
descending order. The view then applies tags, Relistens / Linked opinions, and
sort locally to the rows it has loaded. This makes filtered results incomplete
and causes the Oldest view to paginate in the wrong direction. The Diary is an
owner surface; social Diary visibility remains controlled by the existing
member-profile and activity paths.

## Goals / Non-Goals

**Goals:**
- Make every Diary filter apply before paging and produce exhaustive results.
- Keep a unique, deterministic cursor for tied listen timestamps in either
  sort direction.
- Present results in local calendar month sections without changing stored
  timestamps or server ordering.
- Preserve existing `journalEntries` consumers and Diary write contracts.

**Non-Goals:**
- Add date/rating/provider/tag-entry filter controls or a public Diary search.
- Change Diary visibility, creation, editing, rating snapshots, or activity
  publication.
- Add year summaries, statistics, or a separate calendar navigation view.

## Decisions

### Add an owner-only versioned browse RPC instead of changing legacy RPCs

Add `search_my_listening_diary_v2` with query, scope, sort order, cursor, and
limit parameters. The function binds the profile to `auth.uid()`; callers cannot
use it to enumerate another member's Diary. It returns only manual Diary rows
and preserves the current `public_listening_diary_entry` projection. Existing
`list_my_listening_diary` and `search_listening_diary` remain available for
installed clients and other filtering contracts.

`scope` accepts `all`, `relistens`, or `linked_opinions`; `sort_order` accepts
`newest` or `oldest`. Invalid values, partial cursors, oversized queries, and
out-of-range limits fail with validation errors. The function retains the
existing authentication/rate-limit protections and uses a single, explicit
cursor pair. Newest compares `(played_at, id) < cursor` and orders descending;
Oldest compares `(played_at, id) > cursor` and orders ascending. The RPC uses
the same comparator for both the cursor predicate and order, avoiding page
gaps/duplicates when timestamps tie.

Alternative: locally sort all pages already loaded. Rejected because it cannot
make the filtered result exhaustive and cannot place the first page at the
oldest end of a large history.

### Apply search and scope before keyset paging

The RPC matches normalized title, artist, album, or any normalized Diary tag.
Normalization must be case- and diacritic-insensitive and wildcard characters
in the query remain literal, matching the current client behavior. Linked
opinions only match a non-null link the owner can see. Relisten and link scopes
are evaluated in SQL before the cursor and limit. The query is rate limited and
bounded to the current 200-character contract.

The UI submits the whole `JournalBrowseFilter` as one search state. A change to
query, scope, or sort resets the page cursor and replaces only the Diary browse
results; the store's existing general `journalEntries` cache remains available
to other app surfaces. Debounced query edits and immediate scope/sort changes
must invalidate stale in-flight page results so an older request cannot replace
the active filter's page.

### Group by the user's local calendar month on the client

Keep timestamps canonical and group the server-returned rows using
`Calendar.current` in the UI. Each month section is labeled with localized
month and year (for example, “November 2026”). Because supported sort orders are
chronological, entries for a given month are contiguous; section and row order
follow the selected Newest / Oldest direction. Recompute the presentation from
the loaded filtered pages, so loading older/newer pages extends the relevant
sections without separate aggregate queries.

Alternative: group by UTC month in SQL. Rejected because it can place an entry
in a different calendar month from the user's local listening date and would
make sections differ across the product's intended device-local diary view.

### Keep a dedicated filtered browse cache

Do not repurpose `journalEntries` as the active filtered page. It is read by
other track/detail and editing paths and is used as a general owner Diary cache.
Add separate browse entries, loading flags, cursor state, and active-filter
identity. A monotonically increasing request generation (or equivalent
cancellation-safe token) prevents stale refreshes and pagination from
committing after filters change. Mutations continue refreshing the general
cache; the Diary browse refreshes on return/pull-to-refresh and uses the active
filter to show the latest server result.

## Risks / Trade-offs

- **Database normalization parity**: server matching must preserve Swift's
  case/diacritic folding and escaped substring semantics; add backend fixtures
  for accents and literal `%` / `_`.
- **Ascending cursor errors**: tied timestamps can duplicate or skip rows if
  sort direction and UUID comparison diverge; cover both directions with
  deterministic integration fixtures.
- **Concurrent filter changes**: out-of-order network responses can show stale
  results; verify generation invalidation for both refresh and load-more.
- **Month-boundary timezone differences**: local grouping differs from UTC by
  design; tests supply an explicit calendar/timezone to make boundary behavior
  deterministic.

## Migration Plan

1. Add the versioned RPC and grants without replacing legacy functions; deploy
   it before clients start using it.
2. Add the dedicated store browse cache and full-filter repository request.
3. Render the active browse cache in local year/month sections, preserving
   currently loaded general Diary rows for other consumers.
4. Verify RPC authorization, normalization, scope, and cursor behavior against
   the local Supabase database, then run focused Diary unit/UI tests and the
   complete Simulator suite.
5. Roll back by reverting the client to the legacy page endpoints; leave the
   additive RPC in place until no client depends on it.
