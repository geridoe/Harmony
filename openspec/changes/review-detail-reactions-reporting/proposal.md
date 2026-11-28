# Proposal

## Why

Review detail currently supports only a heart even though the database already
defines four review-reaction kinds, and reporting is not available from the
detail screen. Completing these affordances makes review conversations more
expressive and gives readers a clear safety path without changing review
visibility or moderation authority.

## What Changes

- Expose Heart, Fire, Laugh, and Thinking reactions on review detail, with
  per-kind counts and the viewer's independent on/off state.
- Add a report action to another member's review detail using the existing
  abuse-report sheet and submission RPC; keep owner edit/delete actions intact.
- Preserve existing heart totals on feed cards and keep reaction notifications
  routed to the same review detail; no new public discovery or ranking is
  introduced.

## Capabilities

### New Capabilities
- `review-detail-engagement`: Per-kind review reactions and report affordances
  on review detail, including their visible state and recovery behavior.

### Modified Capabilities

## Impact

`ReviewDetailView`, review engagement models/store/repository, review detail
tests, and the Supabase engagement RPC if its response must expose all reaction
kinds. Reporting reuses `HarmonyReportButton` and the existing
`submit_abuse_report` contract; no new reporting table or target kind is
expected.
