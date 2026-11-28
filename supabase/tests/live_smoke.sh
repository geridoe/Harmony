#!/usr/bin/env bash
set -Eeuo pipefail

repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
plist="$repo_root/Harmony/Info.plist"
supabase_url="$(/usr/libexec/PlistBuddy -c 'Print :SupabaseURL' "$plist")"
publishable_key="$(/usr/libexec/PlistBuddy -c 'Print :SupabasePublishableKey' "$plist")"
smoke_tmp="$(mktemp -d)"
conductor_token=""
collaborator_token=""
directory_token=""
graph_token=""
stage="initialization"

report_failure() {
  printf 'Harmony live smoke failed during: %s\n' "$stage" >&2
  if [[ "${HARMONY_KEEP_SMOKE_ARTIFACTS:-0}" == "1" ]]; then
    printf 'Smoke artifacts retained at: %s\n' "$smoke_tmp" >&2
  fi
}

cleanup_account() {
  local token="$1"
  if [[ -n "$token" ]]; then
    curl --silent --show-error --fail-with-body \
      -X POST "$supabase_url/functions/v1/delete-account" \
      -H "apikey: $publishable_key" \
      -H "Authorization: Bearer $token" \
      -o /dev/null
  fi
}

cleanup() {
  cleanup_account "$graph_token" || true
  cleanup_account "$directory_token" || true
  cleanup_account "$collaborator_token" || true
  cleanup_account "$conductor_token" || true
  if [[ "${HARMONY_KEEP_SMOKE_ARTIFACTS:-0}" != "1" ]]; then
    rm -rf "$smoke_tmp"
  fi
}
trap cleanup EXIT
trap report_failure ERR

anonymous_token() {
  local response_file="$1"
  curl --silent --show-error --fail-with-body \
    -X POST "$supabase_url/auth/v1/signup" \
    -H "apikey: $publishable_key" \
    -H "Content-Type: application/json" \
    --data '{"data":{"test_source":"harmony_live_smoke"}}' \
    -o "$response_file"
  jq -er '.access_token' "$response_file"
}

rpc() {
  local token="$1"
  local function_name="$2"
  local body="$3"
  local output_file="$4"
  if ! curl --silent --show-error --fail-with-body \
    -X POST "$supabase_url/rest/v1/rpc/$function_name" \
    -H "apikey: $publishable_key" \
    -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" \
    --data "$body" \
    -o "$output_file"; then
    jq -c '{code, message, details, hint}' "$output_file" >&2 2>/dev/null || true
    return 1
  fi
}

rpc_status() {
  local token="$1"
  local function_name="$2"
  local body="$3"
  local output_file="$4"
  curl --silent --show-error \
    -X POST "$supabase_url/rest/v1/rpc/$function_name" \
    -H "apikey: $publishable_key" \
    -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" \
    --data "$body" \
    -o "$output_file" \
    -w '%{http_code}'
}

function_status() {
  local token="$1"
  local function_name="$2"
  local body="$3"
  local output_file="$4"
  curl --silent --show-error \
    -X POST "$supabase_url/functions/v1/$function_name" \
    -H "apikey: $publishable_key" \
    -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" \
    --data "$body" \
    -o "$output_file" \
    -w '%{http_code}'
}

rest_get() {
  local token="$1"
  local path="$2"
  local output_file="$3"
  if ! curl --silent --show-error --fail-with-body \
    "$supabase_url/rest/v1/$path" \
    -H "apikey: $publishable_key" \
    -H "Authorization: Bearer $token" \
    -o "$output_file"; then
    jq -c '{code, message, details, hint}' "$output_file" >&2 2>/dev/null || true
    return 1
  fi
}

rest_get_status() {
  local token="$1"
  local path="$2"
  local output_file="$3"
  curl --silent --show-error \
    "$supabase_url/rest/v1/$path" \
    -H "apikey: $publishable_key" \
    -H "Authorization: Bearer $token" \
    -o "$output_file" \
    -w '%{http_code}'
}

rest_patch() {
  local token="$1"
  local path="$2"
  local body="$3"
  local output_file="$4"
  curl --silent --show-error --fail-with-body \
    -X PATCH "$supabase_url/rest/v1/$path" \
    -H "apikey: $publishable_key" \
    -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" \
    -H "Prefer: return=representation" \
    --data "$body" \
    -o "$output_file"
}

rest_patch_status() {
  local token="$1"
  local path="$2"
  local body="$3"
  local output_file="$4"
  curl --silent --show-error \
    -X PATCH "$supabase_url/rest/v1/$path" \
    -H "apikey: $publishable_key" \
    -H "Authorization: Bearer $token" \
    -H "Content-Type: application/json" \
    -H "Prefer: return=representation" \
    --data "$body" \
    -o "$output_file" \
    -w '%{http_code}'
}

new_uuid() {
  uuidgen | tr '[:upper:]' '[:lower:]'
}

stage="anonymous authentication"
conductor_token="$(anonymous_token "$smoke_tmp/conductor-auth.json")"
collaborator_token="$(anonymous_token "$smoke_tmp/collaborator-auth.json")"
conductor_id="$(jq -er '.user.id' "$smoke_tmp/conductor-auth.json")"
collaborator_id="$(jq -er '.user.id' "$smoke_tmp/collaborator-auth.json")"
invite_code="SMK$(printf '%05d' "$((RANDOM % 100000))")"

stage="social Realtime delivery"
realtime_node="${HARMONY_NODE_BINARY:-$(command -v node || true)}"
if [[ -n "$realtime_node" ]]; then
  HARMONY_SUPABASE_URL="$supabase_url" \
  HARMONY_PUBLISHABLE_KEY="$publishable_key" \
  HARMONY_OBSERVER_TOKEN="$conductor_token" \
  HARMONY_ACTOR_TOKEN="$collaborator_token" \
  HARMONY_OBSERVER_ID="$conductor_id" \
  HARMONY_ACTOR_ID="$collaborator_id" \
    "$realtime_node" "$repo_root/supabase/tests/realtime_smoke.mjs"
else
  printf 'Harmony Realtime smoke skipped: set HARMONY_NODE_BINARY to Node.js 22 or newer\n'
fi

stage="Spotify history import authentication boundary"
spotify_history_status="$(function_status "$conductor_token" spotify-history-import '{}' "$smoke_tmp/spotify-history.json")"
[[ "$spotify_history_status" == "404" ]]
jq -e '.error == "spotify_not_connected"' "$smoke_tmp/spotify-history.json" >/dev/null
spotify_presence_status="$(function_status "$conductor_token" spotify-now-listening '{}' "$smoke_tmp/spotify-presence.json")"
[[ "$spotify_presence_status" == "404" ]]
jq -e '.error == "spotify_not_connected"' "$smoke_tmp/spotify-presence.json" >/dev/null

stage="private profile defaults and account settings"
rest_get "$conductor_token" \
  "profile_social_settings?select=profile_id,live_visibility,history_visibility,reviews_visibility,shelf_visibility,rating_visibility,record_harmony_plays&profile_id=eq.$conductor_id" \
  "$smoke_tmp/private-settings.json"
jq -e 'length == 1 and .[0].live_visibility == "private" and .[0].history_visibility == "private" and .[0].reviews_visibility == "private" and .[0].shelf_visibility == "private" and .[0].rating_visibility == "private" and .[0].record_harmony_plays == false' "$smoke_tmp/private-settings.json" >/dev/null
rest_patch "$conductor_token" \
  "profiles?id=eq.$conductor_id" \
  '{"display_name":"Harmony Smoke Conductor"}' \
  "$smoke_tmp/profile-update.json"
jq -e 'length == 1 and .[0].display_name == "Harmony Smoke Conductor"' "$smoke_tmp/profile-update.json" >/dev/null
rest_patch "$conductor_token" \
  "profile_social_settings?profile_id=eq.$conductor_id" \
  '{"live_visibility":"followers","history_visibility":"private","reviews_visibility":"followers","shelf_visibility":"followers","record_harmony_plays":true}' \
  "$smoke_tmp/settings-update.json"
jq -e 'length == 1 and .[0].live_visibility == "followers" and .[0].history_visibility == "private" and .[0].reviews_visibility == "followers" and .[0].shelf_visibility == "followers" and .[0].record_harmony_plays == true' "$smoke_tmp/settings-update.json" >/dev/null

stage="follower discovery search and keyset pagination"
directory_token="$(anonymous_token "$smoke_tmp/directory-auth.json")"
directory_id="$(jq -er '.user.id' "$smoke_tmp/directory-auth.json")"
graph_token="$(anonymous_token "$smoke_tmp/graph-auth.json")"
graph_id="$(jq -er '.user.id' "$smoke_tmp/graph-auth.json")"
directory_marker="H55$(printf '%05d' "$((RANDOM % 100000))")"
directory_marker_lower="$(printf '%s' "$directory_marker" | tr '[:upper:]' '[:lower:]')"
rest_patch "$directory_token" \
  "profiles?id=eq.$directory_id" \
  "{\"display_name\":\"$directory_marker Alpha Directory\"}" \
  "$smoke_tmp/directory-profile-update.json"
rest_patch "$collaborator_token" \
  "profiles?id=eq.$collaborator_id" \
  "{\"display_name\":\"$directory_marker Zulu Directory\"}" \
  "$smoke_tmp/collaborator-directory-profile-update.json"
rest_patch "$graph_token" \
  "profiles?id=eq.$graph_id" \
  '{"display_name":"Harmony Graph Member"}' \
  "$smoke_tmp/graph-profile-update.json"

rpc "$conductor_token" list_social_profiles \
  "{\"p_search\":\"  $directory_marker_lower  \",\"p_after_display_name\":null,\"p_after_id\":null,\"p_limit\":1}" \
  "$smoke_tmp/directory-first-page.json"
jq -e --arg id "$directory_id" --arg name "$directory_marker Alpha Directory" '
  length == 1 and .[0].id == $id and .[0].display_name == $name
' "$smoke_tmp/directory-first-page.json" >/dev/null
directory_cursor_name="$(jq -er '.[0].display_name' "$smoke_tmp/directory-first-page.json")"
directory_cursor_id="$(jq -er '.[0].id' "$smoke_tmp/directory-first-page.json")"
rpc "$conductor_token" list_social_profiles \
  "{\"p_search\":\"$directory_marker_lower\",\"p_after_display_name\":\"$directory_cursor_name\",\"p_after_id\":\"$directory_cursor_id\",\"p_limit\":1}" \
  "$smoke_tmp/directory-second-page.json"
jq -e --arg id "$collaborator_id" --arg name "$directory_marker Zulu Directory" '
  length == 1 and .[0].id == $id and .[0].display_name == $name
' "$smoke_tmp/directory-second-page.json" >/dev/null
rpc "$conductor_token" list_social_profiles \
  "{\"p_search\":\"$directory_marker_lower\",\"p_after_display_name\":\"$(jq -er '.[0].display_name' "$smoke_tmp/directory-second-page.json")\",\"p_after_id\":\"$(jq -er '.[0].id' "$smoke_tmp/directory-second-page.json")\",\"p_limit\":1}" \
  "$smoke_tmp/directory-third-page.json"
[[ "$(jq 'length' "$smoke_tmp/directory-third-page.json")" -eq 0 ]]

rpc "$directory_token" list_social_profiles \
  "{\"p_search\":\"$directory_marker_lower\",\"p_after_display_name\":null,\"p_after_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/directory-self-excluded.json"
jq -e --arg self "$directory_id" --arg other "$collaborator_id" '
  length == 1 and all(.[]; .id != $self) and .[0].id == $other
' "$smoke_tmp/directory-self-excluded.json" >/dev/null
rpc "$conductor_token" list_social_profiles \
  '{"p_search":"   ","p_after_display_name":null,"p_after_id":null,"p_limit":100}' \
  "$smoke_tmp/directory-blank-search.json"
jq -e --arg self "$conductor_id" 'all(.[]; .id != $self)' "$smoke_tmp/directory-blank-search.json" >/dev/null

rpc "$conductor_token" block_social_profile \
  "{\"p_profile_id\":\"$directory_id\"}" \
  "$smoke_tmp/directory-block.json"
rpc "$conductor_token" list_my_blocked_profiles '{}' \
  "$smoke_tmp/directory-owned-blocks.json"
jq -e --arg blocked "$directory_id" --arg name "$directory_marker Alpha Directory" '
  any(.[]; .id == $blocked and .display_name == $name)
' "$smoke_tmp/directory-owned-blocks.json" >/dev/null
rpc "$conductor_token" list_social_profiles \
  "{\"p_search\":\"$directory_marker_lower\",\"p_after_display_name\":null,\"p_after_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/directory-blocked-search.json"
jq -e --arg blocked "$directory_id" --arg visible "$collaborator_id" '
  length == 1 and all(.[]; .id != $blocked) and .[0].id == $visible
' "$smoke_tmp/directory-blocked-search.json" >/dev/null
rpc "$conductor_token" unblock_social_profile \
  "{\"p_profile_id\":\"$directory_id\"}" \
  "$smoke_tmp/directory-unblock.json"
rpc "$conductor_token" list_my_blocked_profiles '{}' \
  "$smoke_tmp/directory-owned-blocks-after-unblock.json"
jq -e --arg unblocked "$directory_id" 'all(.[]; .id != $unblocked)' "$smoke_tmp/directory-owned-blocks-after-unblock.json" >/dev/null
rpc "$conductor_token" list_social_profiles \
  "{\"p_search\":\"$directory_marker_lower\",\"p_after_display_name\":null,\"p_after_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/directory-unblocked-search.json"
jq -e --arg restored "$directory_id" 'length == 2 and any(.[]; .id == $restored)' "$smoke_tmp/directory-unblocked-search.json" >/dev/null
rpc "$directory_token" block_social_profile \
  "{\"p_profile_id\":\"$conductor_id\"}" \
  "$smoke_tmp/directory-reverse-block.json"
rpc "$conductor_token" list_my_blocked_profiles '{}' \
  "$smoke_tmp/directory-blocked-by-other-not-owned.json"
jq -e --arg blocker "$directory_id" 'all(.[]; .id != $blocker)' "$smoke_tmp/directory-blocked-by-other-not-owned.json" >/dev/null
rpc "$directory_token" list_my_blocked_profiles '{}' \
  "$smoke_tmp/directory-reverse-owned-blocks.json"
jq -e --arg blocked "$conductor_id" --arg name "Harmony Smoke Conductor" '
  any(.[]; .id == $blocked and .display_name == $name)
' "$smoke_tmp/directory-reverse-owned-blocks.json" >/dev/null
rpc "$conductor_token" list_social_profiles \
  "{\"p_search\":\"$directory_marker_lower\",\"p_after_display_name\":null,\"p_after_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/directory-reverse-blocked-search.json"
jq -e --arg blocked "$directory_id" --arg visible "$collaborator_id" '
  length == 1 and all(.[]; .id != $blocked) and .[0].id == $visible
' "$smoke_tmp/directory-reverse-blocked-search.json" >/dev/null
rpc "$directory_token" unblock_social_profile \
  "{\"p_profile_id\":\"$conductor_id\"}" \
  "$smoke_tmp/directory-reverse-unblock.json"
rpc "$directory_token" list_my_blocked_profiles '{}' \
  "$smoke_tmp/directory-reverse-owned-blocks-after-unblock.json"
jq -e --arg unblocked "$conductor_id" 'all(.[]; .id != $unblocked)' "$smoke_tmp/directory-reverse-owned-blocks-after-unblock.json" >/dev/null

partial_directory_cursor_status="$(rpc_status "$conductor_token" list_social_profiles \
  "{\"p_search\":null,\"p_after_display_name\":\"$directory_cursor_name\",\"p_after_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/directory-partial-cursor.json")"
[[ "$partial_directory_cursor_status" == "400" ]]
blank_directory_cursor_status="$(rpc_status "$conductor_token" list_social_profiles \
  "{\"p_search\":null,\"p_after_display_name\":\"   \",\"p_after_id\":\"$directory_cursor_id\",\"p_limit\":50}" \
  "$smoke_tmp/directory-blank-cursor.json")"
[[ "$blank_directory_cursor_status" == "400" ]]
zero_directory_limit_status="$(rpc_status "$conductor_token" list_social_profiles \
  '{"p_search":null,"p_after_display_name":null,"p_after_id":null,"p_limit":0}' \
  "$smoke_tmp/directory-zero-limit.json")"
[[ "$zero_directory_limit_status" == "400" ]]
oversized_directory_limit_status="$(rpc_status "$conductor_token" list_social_profiles \
  '{"p_search":null,"p_after_display_name":null,"p_after_id":null,"p_limit":101}' \
  "$smoke_tmp/directory-oversized-limit.json")"
[[ "$oversized_directory_limit_status" == "400" ]]

stage="social follow enforcement"
rpc "$conductor_token" request_social_follow \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/follow-request.json"
rest_get "$collaborator_token" \
  "social_notifications?select=id,kind,actor_id,read_at&kind=eq.follow_request&actor_id=eq.$conductor_id&order=created_at.desc&limit=1" \
  "$smoke_tmp/follow-notification.json"
follow_notification_id="$(jq -er '.[0].id' "$smoke_tmp/follow-notification.json")"
jq -e --arg actor "$conductor_id" 'length == 1 and .[0].kind == "follow_request" and .[0].actor_id == $actor and .[0].read_at == null' "$smoke_tmp/follow-notification.json" >/dev/null
rest_get "$collaborator_token" \
  "social_notifications?select=id,kind,created_at,read_at,actor:profiles!social_notifications_actor_id_fkey(display_name),review:music_reviews!social_notifications_review_id_fkey(subject_title,canonical_tracks(title,artist,album,duration_ms,artwork_url,is_explicit))&id=eq.$follow_notification_id" \
  "$smoke_tmp/follow-notification-client-shape.json"
jq -e 'length == 1 and .[0].actor.display_name == "Harmony Smoke Conductor" and .[0].review == null' "$smoke_tmp/follow-notification-client-shape.json" >/dev/null
rpc "$collaborator_token" respond_to_social_follow \
  "{\"p_requester_id\":\"$conductor_id\",\"p_accept\":true}" \
  "$smoke_tmp/follow-accept.json"
rest_get "$conductor_token" \
  "social_notifications?select=id,kind,actor_id&kind=eq.follow_accepted&actor_id=eq.$collaborator_id&order=created_at.desc&limit=1" \
  "$smoke_tmp/accepted-notification.json"
jq -e --arg actor "$collaborator_id" 'length == 1 and .[0].kind == "follow_accepted" and .[0].actor_id == $actor' "$smoke_tmp/accepted-notification.json" >/dev/null
rpc "$collaborator_token" mark_social_notifications_read \
  "{\"p_notification_id\":\"$follow_notification_id\"}" \
  "$smoke_tmp/notification-read.json"
[[ "$(jq -er '.' "$smoke_tmp/notification-read.json")" == "1" ]]
rest_get "$conductor_token" \
  "social_follows?select=follower_id,followed_id,state&follower_id=eq.$conductor_id&followed_id=eq.$collaborator_id" \
  "$smoke_tmp/follows.json"
jq -e 'length == 1 and .[0].state == "accepted"' "$smoke_tmp/follows.json" >/dev/null

stage="privacy-safe member follower and following graph"
# Requested edges are relationship-management state, not profile graph rows.
rpc "$directory_token" request_social_follow \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-pending-request.json"

# Give the target two accepted followers and two accepted following accounts so
# both destinations exercise real keyset continuation. The conductor/target
# relationship becomes mutual; the fourth account remains independent for
# viewer-relative block filtering.
rpc "$graph_token" request_social_follow \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-follow-target-request.json"
rpc "$collaborator_token" respond_to_social_follow \
  "{\"p_requester_id\":\"$graph_id\",\"p_accept\":true}" \
  "$smoke_tmp/graph-follow-target-accept.json"
rpc "$collaborator_token" request_social_follow \
  "{\"p_profile_id\":\"$conductor_id\"}" \
  "$smoke_tmp/target-follow-conductor-request.json"
rpc "$conductor_token" respond_to_social_follow \
  "{\"p_requester_id\":\"$collaborator_id\",\"p_accept\":true}" \
  "$smoke_tmp/target-follow-conductor-accept.json"
rpc "$collaborator_token" request_social_follow \
  "{\"p_profile_id\":\"$graph_id\"}" \
  "$smoke_tmp/target-follow-graph-request.json"
rpc "$graph_token" respond_to_social_follow \
  "{\"p_requester_id\":\"$collaborator_id\",\"p_accept\":true}" \
  "$smoke_tmp/target-follow-graph-accept.json"

rpc "$conductor_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-viewer-overview.json"
jq -e '
  (if type == "array" then .[0] else . end)
  | type == "object"
  and (keys | sort) == [
    "avatar_url","average_rating","diary_entry_count","display_name",
    "follower_count","following_count","follows_viewer",
    "incoming_follow_state","is_self","loved_music_count",
    "music_list_count","outgoing_follow_state","profile_id","rating_count",
    "ratings_visible","viewer_follows","written_review_count"
  ]
' "$smoke_tmp/graph-viewer-overview.json" >/dev/null
jq -e '
  (if type == "array" then .[0] else . end)
  | .follower_count == 2 and .following_count == 2
' "$smoke_tmp/graph-viewer-overview.json" >/dev/null
graph_follower_count="$(jq -er '(if type == "array" then .[0] else . end) | .follower_count' "$smoke_tmp/graph-viewer-overview.json")"
graph_following_count="$(jq -er '(if type == "array" then .[0] else . end) | .following_count' "$smoke_tmp/graph-viewer-overview.json")"
rpc "$collaborator_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-owner-overview.json"
jq -e '
  (if type == "array" then .[0] else . end)
  | .follower_count == 2 and .following_count == 2
' "$smoke_tmp/graph-owner-overview.json" >/dev/null

rpc "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"FOLLOWERS\",\"p_after_display_name\":null,\"p_after_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/graph-followers-all.json"
jq -e --arg self "$conductor_id" --arg graph "$graph_id" --arg pending "$directory_id" '
  length == 2
  and (map(.profile_id) | sort) == ([$self, $graph] | sort)
  and all(.[];
    (keys | sort) == ["avatar_url","display_name","incoming_follow_state","outgoing_follow_state","profile_id"]
  )
  and all(.[]; .profile_id != $pending)
  and (.[] | select(.profile_id == $self)
       | .outgoing_follow_state == null and .incoming_follow_state == null)
' "$smoke_tmp/graph-followers-all.json" >/dev/null
[[ "$(jq 'length' "$smoke_tmp/graph-followers-all.json")" -eq "$graph_follower_count" ]]
rpc "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"following\",\"p_after_display_name\":null,\"p_after_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/graph-following-all.json"
jq -e --arg self "$conductor_id" --arg graph "$graph_id" '
  length == 2 and (map(.profile_id) | sort) == ([$self, $graph] | sort)
' "$smoke_tmp/graph-following-all.json" >/dev/null
[[ "$(jq 'length' "$smoke_tmp/graph-following-all.json")" -eq "$graph_following_count" ]]

# A case-insensitive display-name cursor and UUID tiebreaker produce two dense,
# nonoverlapping pages, followed by an empty terminal page.
rpc "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"followers\",\"p_after_display_name\":null,\"p_after_id\":null,\"p_limit\":1}" \
  "$smoke_tmp/graph-followers-first.json"
graph_cursor_name="$(jq -er '.[0].display_name' "$smoke_tmp/graph-followers-first.json")"
graph_cursor_name_upper="$(printf '%s' "$graph_cursor_name" | tr '[:lower:]' '[:upper:]')"
graph_cursor_id="$(jq -er '.[0].profile_id' "$smoke_tmp/graph-followers-first.json")"
rpc "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"followers\",\"p_after_display_name\":\"$graph_cursor_name_upper\",\"p_after_id\":\"$graph_cursor_id\",\"p_limit\":1}" \
  "$smoke_tmp/graph-followers-second.json"
jq -e --arg first "$graph_cursor_id" 'length == 1 and .[0].profile_id != $first' \
  "$smoke_tmp/graph-followers-second.json" >/dev/null
graph_second_cursor_name="$(jq -er '.[0].display_name' "$smoke_tmp/graph-followers-second.json")"
graph_second_cursor_id="$(jq -er '.[0].profile_id' "$smoke_tmp/graph-followers-second.json")"
rpc "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"followers\",\"p_after_display_name\":\"$graph_second_cursor_name\",\"p_after_id\":\"$graph_second_cursor_id\",\"p_limit\":1}" \
  "$smoke_tmp/graph-followers-terminal.json"
[[ "$(jq 'length' "$smoke_tmp/graph-followers-terminal.json")" -eq 0 ]]

# A listed account's block relationship with the viewer affects neither its
# accepted edge with the target nor what the target sees, but it is removed
# from this viewer's count and both profile destinations.
rpc "$graph_token" block_social_profile \
  "{\"p_profile_id\":\"$conductor_id\"}" \
  "$smoke_tmp/graph-member-blocks-viewer.json"
rpc "$conductor_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-viewer-filtered-overview.json"
jq -e '
  (if type == "array" then .[0] else . end)
  | .follower_count == 1 and .following_count == 1
' "$smoke_tmp/graph-viewer-filtered-overview.json" >/dev/null
rpc "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"followers\",\"p_limit\":100}" \
  "$smoke_tmp/graph-viewer-filtered-followers.json"
jq -e --arg self "$conductor_id" --arg hidden "$graph_id" '
  length == 1 and .[0].profile_id == $self and all(.[]; .profile_id != $hidden)
' "$smoke_tmp/graph-viewer-filtered-followers.json" >/dev/null
rpc "$collaborator_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-owner-unfiltered-overview.json"
jq -e '
  (if type == "array" then .[0] else . end)
  | .follower_count == 2 and .following_count == 2
' "$smoke_tmp/graph-owner-unfiltered-overview.json" >/dev/null

# Missing and blocked follow requests share the same exact unavailable result.
graph_missing_profile_id="$(new_uuid)"
missing_follow_request_status="$(rpc_status "$conductor_token" request_social_follow \
  "{\"p_profile_id\":\"$graph_missing_profile_id\"}" \
  "$smoke_tmp/graph-missing-follow-request.json")"
blocked_follow_request_status="$(rpc_status "$conductor_token" request_social_follow \
  "{\"p_profile_id\":\"$graph_id\"}" \
  "$smoke_tmp/graph-blocked-follow-request.json")"
[[ "$blocked_follow_request_status" == "$missing_follow_request_status" ]]
jq -e --slurpfile missing "$smoke_tmp/graph-missing-follow-request.json" '
  .code == $missing[0].code and .message == $missing[0].message
' "$smoke_tmp/graph-blocked-follow-request.json" >/dev/null
rpc "$graph_token" unblock_social_profile \
  "{\"p_profile_id\":\"$conductor_id\"}" \
  "$smoke_tmp/graph-member-unblocks-viewer.json"

# Exercise the opposite member/viewer block direction, then restore it.
rpc "$conductor_token" block_social_profile \
  "{\"p_profile_id\":\"$graph_id\"}" \
  "$smoke_tmp/graph-viewer-blocks-member.json"
rpc "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"following\",\"p_limit\":100}" \
  "$smoke_tmp/graph-viewer-filtered-following.json"
jq -e --arg self "$conductor_id" --arg hidden "$graph_id" '
  length == 1 and .[0].profile_id == $self and all(.[]; .profile_id != $hidden)
' "$smoke_tmp/graph-viewer-filtered-following.json" >/dev/null
rpc "$conductor_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-viewer-forward-filtered-overview.json"
jq -e '
  (if type == "array" then .[0] else . end)
  | .follower_count == 1 and .following_count == 1
' "$smoke_tmp/graph-viewer-forward-filtered-overview.json" >/dev/null
rpc "$conductor_token" unblock_social_profile \
  "{\"p_profile_id\":\"$graph_id\"}" \
  "$smoke_tmp/graph-viewer-unblocks-member.json"

partial_graph_cursor_status="$(rpc_status "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"followers\",\"p_after_display_name\":\"$graph_cursor_name\",\"p_after_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/graph-partial-cursor.json")"
blank_graph_cursor_status="$(rpc_status "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"followers\",\"p_after_display_name\":\"   \",\"p_after_id\":\"$graph_cursor_id\",\"p_limit\":50}" \
  "$smoke_tmp/graph-blank-cursor.json")"
invalid_graph_direction_status="$(rpc_status "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"requests\",\"p_limit\":50}" \
  "$smoke_tmp/graph-invalid-direction.json")"
zero_graph_limit_status="$(rpc_status "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"followers\",\"p_limit\":0}" \
  "$smoke_tmp/graph-zero-limit.json")"
oversized_graph_limit_status="$(rpc_status "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"following\",\"p_limit\":101}" \
  "$smoke_tmp/graph-oversized-limit.json")"
[[ "$partial_graph_cursor_status" == "400" ]]
[[ "$blank_graph_cursor_status" == "400" ]]
[[ "$invalid_graph_direction_status" == "400" ]]
[[ "$zero_graph_limit_status" == "400" ]]
[[ "$oversized_graph_limit_status" == "400" ]]

# The raw arbitrary-pair helper is not a client RPC anymore.
raw_block_helper_status="$(rpc_status "$conductor_token" social_accounts_are_blocked \
  "{\"p_left_id\":\"$collaborator_id\",\"p_right_id\":\"$graph_id\"}" \
  "$smoke_tmp/graph-raw-helper-denied.json")"
[[ "$raw_block_helper_status" == "401" || "$raw_block_helper_status" == "403" || "$raw_block_helper_status" == "404" ]]
viewer_block_helper_public_status="$(rpc_status "$conductor_token" viewer_social_account_is_blocked \
  "{\"p_profile_id\":\"$graph_id\"}" \
  "$smoke_tmp/graph-viewer-helper-public-denied.json")"
[[ "$viewer_block_helper_public_status" == "404" ]]
viewer_block_helper_private_status="$(curl --silent --show-error \
  -X POST "$supabase_url/rest/v1/rpc/viewer_social_account_is_blocked" \
  -H "apikey: $publishable_key" \
  -H "Authorization: Bearer $conductor_token" \
  -H "Content-Type: application/json" \
  -H "Content-Profile: private" \
  --data "{\"p_profile_id\":\"$graph_id\"}" \
  -o "$smoke_tmp/graph-viewer-helper-private-denied.json" \
  -w '%{http_code}')"
[[ "$viewer_block_helper_private_status" == "404" || "$viewer_block_helper_private_status" == "406" ]]

# Exact target lists use the same missing/either-direction-block boundary as
# the profile overview. Compare both status and structured error body.
missing_graph_followers_status="$(rpc_status "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$graph_missing_profile_id\",\"p_direction\":\"followers\",\"p_limit\":50}" \
  "$smoke_tmp/graph-missing-followers.json")"
missing_graph_following_status="$(rpc_status "$conductor_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$graph_missing_profile_id\",\"p_direction\":\"following\",\"p_limit\":50}" \
  "$smoke_tmp/graph-missing-following.json")"
rpc "$graph_token" block_social_profile \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-blocks-target.json"
blocked_graph_followers_status="$(rpc_status "$graph_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"followers\",\"p_limit\":50}" \
  "$smoke_tmp/graph-blocked-followers.json")"
blocked_graph_following_status="$(rpc_status "$graph_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_direction\":\"following\",\"p_limit\":50}" \
  "$smoke_tmp/graph-blocked-following.json")"
reverse_blocked_graph_followers_status="$(rpc_status "$collaborator_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$graph_id\",\"p_direction\":\"followers\",\"p_limit\":50}" \
  "$smoke_tmp/graph-reverse-blocked-followers.json")"
reverse_blocked_graph_following_status="$(rpc_status "$collaborator_token" list_member_profile_connections \
  "{\"p_profile_id\":\"$graph_id\",\"p_direction\":\"following\",\"p_limit\":50}" \
  "$smoke_tmp/graph-reverse-blocked-following.json")"
[[ "$blocked_graph_followers_status" == "$missing_graph_followers_status" ]]
[[ "$blocked_graph_following_status" == "$missing_graph_following_status" ]]
[[ "$reverse_blocked_graph_followers_status" == "$missing_graph_followers_status" ]]
[[ "$reverse_blocked_graph_following_status" == "$missing_graph_following_status" ]]
jq -e --slurpfile missing "$smoke_tmp/graph-missing-followers.json" '
  .code == $missing[0].code and .message == $missing[0].message
' "$smoke_tmp/graph-blocked-followers.json" >/dev/null
jq -e --slurpfile missing "$smoke_tmp/graph-missing-following.json" '
  .code == $missing[0].code and .message == $missing[0].message
' "$smoke_tmp/graph-blocked-following.json" >/dev/null
jq -e --slurpfile missing "$smoke_tmp/graph-missing-followers.json" '
  .code == $missing[0].code and .message == $missing[0].message
' "$smoke_tmp/graph-reverse-blocked-followers.json" >/dev/null
jq -e --slurpfile missing "$smoke_tmp/graph-missing-following.json" '
  .code == $missing[0].code and .message == $missing[0].message
' "$smoke_tmp/graph-reverse-blocked-following.json" >/dev/null
rpc "$graph_token" unblock_social_profile \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/graph-unblocks-target.json"
# Remove the dedicated graph fixture now so its follow notifications and edges
# cannot change the later notification/block scenarios, which intentionally
# isolate the original three accounts.
cleanup_account "$graph_token"
graph_token=""

stage="session creation and join"
rpc "$conductor_token" create_session \
  "{\"p_title\":\"Harmony live smoke\",\"p_invite_code\":\"$invite_code\",\"p_playback_mode\":\"queue_only\",\"p_allow_collaborator_invites\":true,\"p_expires_at\":null}" \
  "$smoke_tmp/session.json"
session_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/session.json")"
jq -e '(if type == "array" then .[0] else . end) | .playback_mode == "queue_only" and .allow_collaborator_reordering == true' "$smoke_tmp/session.json" >/dev/null

rpc "$collaborator_token" join_session_by_invite \
  "{\"p_invite_code\":\"$invite_code\"}" \
  "$smoke_tmp/join.json"
joined_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/join.json")"
[[ "$joined_id" == "$session_id" ]]

stage="recent-session visibility"
rest_get "$collaborator_token" \
  'sessions?select=id,title,ended_at,expires_at,playback_mode,allow_collaborator_reordering&order=created_at.desc&limit=20' \
  "$smoke_tmp/recent-sessions.json"
jq -e --arg session "$session_id" '.[] | select(.id == $session and .allow_collaborator_reordering == true)' "$smoke_tmp/recent-sessions.json" >/dev/null

stage="session setting Realtime projection"
if [[ -n "$realtime_node" ]]; then
  HARMONY_SUPABASE_URL="$supabase_url" \
  HARMONY_PUBLISHABLE_KEY="$publishable_key" \
  HARMONY_CONDUCTOR_TOKEN="$conductor_token" \
  HARMONY_SESSION_ID="$session_id" \
    "$realtime_node" "$repo_root/supabase/tests/session_settings_realtime_smoke.mjs"
else
  printf 'Harmony session-settings Realtime smoke skipped: set HARMONY_NODE_BINARY to Node.js 22 or newer\n'
fi

stage="provider track canonicalization"
invalid_catalog_artwork_status="$(rpc_status "$conductor_token" resolve_harmony_track \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-invalid-artwork","p_title":"Invalid Artwork Track","p_artist":"Harmony Test Artist","p_artwork_url":"http://example.com/not-secure.jpg","p_deep_link":"https://open.spotify.com/track/harmony-invalid-artwork"}' \
  "$smoke_tmp/invalid-catalog-artwork.json")"
[[ "$invalid_catalog_artwork_status" == "400" ]]
invalid_catalog_link_status="$(rpc_status "$conductor_token" resolve_harmony_track \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-invalid-link","p_title":"Invalid Link Track","p_artist":"Harmony Test Artist","p_artwork_url":"https://example.com/secure.jpg","p_deep_link":"https://open.spotify.com.evil.example/track/harmony-invalid-link"}' \
  "$smoke_tmp/invalid-catalog-link.json")"
[[ "$invalid_catalog_link_status" == "400" ]]
rpc "$conductor_token" resolve_harmony_track \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-smoke-valid-url","p_title":"Harmony Spotify URL Smoke","p_artist":"Harmony Test Artist","p_album":"Harmony Test Album","p_duration_ms":180000,"p_artwork_url":"https://i.scdn.co/image/harmony-smoke","p_is_explicit":false,"p_deep_link":"https://open.spotify.com/track/harmony-smoke-valid-url"}' \
  "$smoke_tmp/spotify-url-track.json"
spotify_url_track_id="$(jq -er '.' "$smoke_tmp/spotify-url-track.json")"
rpc "$conductor_token" resolve_harmony_track \
  '{"p_provider":"apple_music","p_provider_id":"harmony-smoke-apple-track","p_title":"Harmony Smoke Track","p_artist":"Harmony Test Artist","p_album":"Harmony Test Album","p_duration_ms":180000,"p_artwork_url":"https://is1-ssl.mzstatic.com/image/thumb/harmony-smoke/300x300.jpg","p_is_explicit":false,"p_deep_link":"https://music.apple.com/us/song/harmony-smoke/123456789"}' \
  "$smoke_tmp/canonical-track.json"
canonical_track_id="$(jq -er '.' "$smoke_tmp/canonical-track.json")"
rpc "$conductor_token" resolve_harmony_track \
  '{"p_provider":"apple_music","p_provider_id":"harmony-smoke-apple-track","p_title":"Changed display title","p_artist":"Changed display artist","p_album":null,"p_duration_ms":181000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":null}' \
  "$smoke_tmp/canonical-track-repeat.json"
[[ "$(jq -er '.' "$smoke_tmp/canonical-track-repeat.json")" == "$canonical_track_id" ]]

invalid_isrc_status="$(rpc_status "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-invalid-isrc","p_title":"Invalid ISRC","p_artist":"Harmony Test Artist","p_album":"Identity","p_duration_ms":180000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":null,"p_isrc":"not-an-isrc","p_storefront":"global"}' \
  "$smoke_tmp/invalid-isrc.json")"
[[ "$invalid_isrc_status" == "400" ]]
invalid_storefront_status="$(rpc_status "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-invalid-storefront","p_title":"Invalid Storefront","p_artist":"Harmony Test Artist","p_album":"Identity","p_duration_ms":180000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":null,"p_isrc":null,"p_storefront":"north-america"}' \
  "$smoke_tmp/invalid-storefront.json")"
[[ "$invalid_storefront_status" == "400" ]]

rpc "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-cross-isrc","p_title":"Cross Provider Recording","p_artist":"Harmony Identity","p_album":"Original Album","p_duration_ms":180000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":"https://open.spotify.com/track/harmony-cross-isrc","p_isrc":"QZHAR2600101","p_storefront":"global"}' \
  "$smoke_tmp/cross-isrc-spotify.json"
cross_isrc_track_id="$(jq -er '.' "$smoke_tmp/cross-isrc-spotify.json")"
rpc "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"apple_music","p_provider_id":"harmony-cross-isrc-apple","p_title":"Cross Provider Recording","p_artist":"Harmony Identity","p_album":"Compilation Album","p_duration_ms":181000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":"https://music.apple.com/us/song/harmony-cross-isrc/90101","p_isrc":"qz-har-26-00101","p_storefront":"us"}' \
  "$smoke_tmp/cross-isrc-apple.json"
[[ "$(jq -er '.' "$smoke_tmp/cross-isrc-apple.json")" == "$cross_isrc_track_id" ]]
rpc "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-cross-isrc-alt","p_title":"Cross Provider Recording","p_artist":"Harmony Identity","p_album":"Deluxe Album","p_duration_ms":180500,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":"https://open.spotify.com/track/harmony-cross-isrc-alt","p_isrc":"QZHAR2600101","p_storefront":"global"}' \
  "$smoke_tmp/cross-isrc-spotify-alt.json"
[[ "$(jq -er '.' "$smoke_tmp/cross-isrc-spotify-alt.json")" == "$cross_isrc_track_id" ]]
rest_get "$conductor_token" \
  "provider_tracks?select=provider,provider_id,storefront&canonical_track_id=eq.$cross_isrc_track_id" \
  "$smoke_tmp/cross-isrc-mappings.json"
jq -e 'length == 3' "$smoke_tmp/cross-isrc-mappings.json" >/dev/null

rpc "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-variant-studio","p_title":"Same Name","p_artist":"Harmony Versions","p_album":"Studio","p_duration_ms":180000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":null,"p_isrc":"QZHAR2600201","p_storefront":"global"}' \
  "$smoke_tmp/variant-studio.json"
rpc "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-variant-live","p_title":"Same Name","p_artist":"Harmony Versions","p_album":"Live","p_duration_ms":205000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":null,"p_isrc":"QZHAR2600202","p_storefront":"global"}' \
  "$smoke_tmp/variant-live.json"
[[ "$(jq -er '.' "$smoke_tmp/variant-studio.json")" != "$(jq -er '.' "$smoke_tmp/variant-live.json")" ]]

rpc "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:track:harmony-metadata-match","p_title":"  Metadata   Match  ","p_artist":"Harmony Identity","p_album":"Shared Album","p_duration_ms":180000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":null,"p_isrc":null,"p_storefront":"global"}' \
  "$smoke_tmp/metadata-match-spotify.json"
metadata_match_track_id="$(jq -er '.' "$smoke_tmp/metadata-match-spotify.json")"
rpc "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"apple_music","p_provider_id":"harmony-metadata-match-apple","p_title":"metadata match","p_artist":"harmony identity","p_album":"shared album","p_duration_ms":181999,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":null,"p_isrc":null,"p_storefront":"us"}' \
  "$smoke_tmp/metadata-match-apple.json"
[[ "$(jq -er '.' "$smoke_tmp/metadata-match-apple.json")" == "$metadata_match_track_id" ]]
rpc "$conductor_token" resolve_harmony_track_v2 \
  '{"p_provider":"apple_music","p_provider_id":"harmony-metadata-missing-album","p_title":"Metadata Match","p_artist":"Harmony Identity","p_album":null,"p_duration_ms":180000,"p_artwork_url":null,"p_is_explicit":false,"p_deep_link":null,"p_isrc":null,"p_storefront":"us"}' \
  "$smoke_tmp/metadata-missing-album.json"
[[ "$(jq -er '.' "$smoke_tmp/metadata-missing-album.json")" != "$metadata_match_track_id" ]]

canonical_pids=()
for canonical_index in 1 2 3 4; do
  rpc "$conductor_token" resolve_harmony_track_v2 \
    "{\"p_provider\":\"spotify\",\"p_provider_id\":\"spotify:track:harmony-concurrent-$canonical_index\",\"p_title\":\"Concurrent Recording\",\"p_artist\":\"Harmony Identity\",\"p_album\":\"Concurrency\",\"p_duration_ms\":180000,\"p_artwork_url\":null,\"p_is_explicit\":false,\"p_deep_link\":null,\"p_isrc\":\"QZHAR2600102\",\"p_storefront\":\"global\"}" \
    "$smoke_tmp/concurrent-canonical-$canonical_index.json" &
  canonical_pids+=("$!")
done
for canonical_pid in "${canonical_pids[@]}"; do wait "$canonical_pid"; done
jq -s -e 'unique | length == 1' "$smoke_tmp"/concurrent-canonical-*.json >/dev/null

stage="synchronized Eavesdrop share lifecycle"
rpc "$conductor_token" publish_listening_state \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_source_provider\":\"apple_music\",\"p_source_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_playback_state\":\"playing\",\"p_observed_position_ms\":10123,\"p_duration_ms\":180000,\"p_generation\":0,\"p_client_sequence\":0}" \
  "$smoke_tmp/listen-along-start.json"
listen_along_share_id="$(jq -er '.[0].listening_share_id' "$smoke_tmp/listen-along-start.json")"
listen_along_first_broadcast_id="$(jq -er '.[0].broadcast_id' "$smoke_tmp/listen-along-start.json")"
jq -e '
  length == 1 and .[0].generation == 0 and .[0].client_sequence == 0
  and .[0].playback_state == "playing"
  and .[0].position_anchor_ms == 10000 and .[0].idempotent == false
  and .[0].anchor_server_at != null and .[0].heartbeat_at != null
  and .[0].expires_at != null
' "$smoke_tmp/listen-along-start.json" >/dev/null

rpc "$collaborator_token" get_live_listen_along_state \
  "{\"p_listening_share_id\":\"$listen_along_share_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/listen-along-follower-state.json"
jq -e --arg share "$listen_along_share_id" --arg host "$conductor_id" '
  length == 1 and .[0].listening_share_id == $share
  and .[0].host_profile_id == $host and .[0].generation == 0
  and .[0].canonical_track_id != null
  and .[0].track_title == "Cross Provider Recording"
  and .[0].source_provider == "apple_music"
  and .[0].viewer_provider == "spotify"
  and (.[] | .viewer_provider_track_id | length) > 0
  and .[0].projected_position_ms >= .[0].position_anchor_ms
  and .[0].projected_position_ms <= .[0].track_duration_ms
  and .[0].server_now != null
' "$smoke_tmp/listen-along-follower-state.json" >/dev/null
rpc "$collaborator_token" list_live_listen_alongs \
  '{"p_viewer_provider":"spotify","p_storefront":"global"}' \
  "$smoke_tmp/listen-along-follower-list.json"
jq -e --arg share "$listen_along_share_id" \
  'any(.[]; .listening_share_id == $share)' \
  "$smoke_tmp/listen-along-follower-list.json" >/dev/null
rpc "$directory_token" get_live_listen_along_state \
  "{\"p_listening_share_id\":\"$listen_along_share_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/listen-along-nonfollower-state.json"
[[ "$(jq 'length' "$smoke_tmp/listen-along-nonfollower-state.json")" -eq 0 ]]

listen_along_patch_status="$(rest_patch_status "$collaborator_token" \
  "listening_presence?profile_id=eq.$conductor_id" \
  '{"position_anchor_ms":0}' \
  "$smoke_tmp/listen-along-forbidden-follower-write.json")"
[[ "$listen_along_patch_status" == "401" || "$listen_along_patch_status" == "403" ]]

rpc "$conductor_token" publish_listening_state \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_source_provider\":\"apple_music\",\"p_source_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_playback_state\":\"paused\",\"p_observed_position_ms\":22222,\"p_duration_ms\":180000,\"p_generation\":0,\"p_client_sequence\":1}" \
  "$smoke_tmp/listen-along-pause.json"
jq -e --arg broadcast "$listen_along_first_broadcast_id" '
  length == 1 and .[0].broadcast_id == $broadcast
  and .[0].generation == 0 and .[0].client_sequence == 1
  and .[0].playback_state == "paused"
  and .[0].position_anchor_ms == 22250 and .[0].idempotent == false
' "$smoke_tmp/listen-along-pause.json" >/dev/null
rpc "$conductor_token" publish_listening_state \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_source_provider\":\"apple_music\",\"p_source_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_playback_state\":\"paused\",\"p_observed_position_ms\":22222,\"p_duration_ms\":180000,\"p_generation\":0,\"p_client_sequence\":1}" \
  "$smoke_tmp/listen-along-duplicate.json"
jq -e --arg broadcast "$listen_along_first_broadcast_id" '
  length == 1 and .[0].broadcast_id == $broadcast
  and .[0].idempotent == true and .[0].position_anchor_ms == 22250
' "$smoke_tmp/listen-along-duplicate.json" >/dev/null
listen_along_stale_status="$(rpc_status "$conductor_token" publish_listening_state \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_source_provider\":\"apple_music\",\"p_source_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_playback_state\":\"playing\",\"p_observed_position_ms\":1000,\"p_duration_ms\":180000,\"p_generation\":0,\"p_client_sequence\":0}" \
  "$smoke_tmp/listen-along-stale.json")"
[[ "$listen_along_stale_status" == "409" ]]
jq -e '.details == "listening_state_stale"' \
  "$smoke_tmp/listen-along-stale.json" >/dev/null

rpc "$conductor_token" publish_listening_state \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_source_provider\":\"apple_music\",\"p_source_provider_track_id\":\"harmony-smoke-apple-track\",\"p_playback_state\":\"playing\",\"p_observed_position_ms\":500,\"p_duration_ms\":180000,\"p_generation\":1,\"p_client_sequence\":0}" \
  "$smoke_tmp/listen-along-next-track.json"
listen_along_second_broadcast_id="$(jq -er '.[0].broadcast_id' "$smoke_tmp/listen-along-next-track.json")"
[[ "$listen_along_second_broadcast_id" != "$listen_along_first_broadcast_id" ]]
jq -e --arg share "$listen_along_share_id" '
  length == 1 and .[0].listening_share_id == $share
  and .[0].generation == 1 and .[0].client_sequence == 0
  and .[0].position_anchor_ms == 500
' "$smoke_tmp/listen-along-next-track.json" >/dev/null
rpc "$conductor_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listen_along_first_broadcast_id\",\"p_viewer_provider\":\"apple_music\",\"p_storefront\":\"us\"}" \
  "$smoke_tmp/listen-along-old-host-snapshot.json"
jq -e '
  length == 1 and .[0].ended_at != null
  and .[0].ended_reason == "superseded"
' "$smoke_tmp/listen-along-old-host-snapshot.json" >/dev/null
rpc "$collaborator_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listen_along_first_broadcast_id\",\"p_viewer_provider\":\"apple_music\",\"p_storefront\":\"us\"}" \
  "$smoke_tmp/listen-along-old-follower-snapshot.json"
[[ "$(jq 'length' "$smoke_tmp/listen-along-old-follower-snapshot.json")" -eq 0 ]]

rpc "$conductor_token" stop_listening_share '{}' \
  "$smoke_tmp/listen-along-stop.json"
[[ "$(jq -er '.' "$smoke_tmp/listen-along-stop.json")" == "true" ]]
rpc "$collaborator_token" get_live_listen_along_state \
  "{\"p_listening_share_id\":\"$listen_along_share_id\",\"p_viewer_provider\":\"apple_music\",\"p_storefront\":\"us\"}" \
  "$smoke_tmp/listen-along-ended-state.json"
[[ "$(jq 'length' "$smoke_tmp/listen-along-ended-state.json")" -eq 0 ]]

stage="follower listening visibility"
presence_expires_at="$(date -u -v+5M '+%Y-%m-%dT%H:%M:%SZ')"
rpc "$collaborator_token" publish_listening_presence \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_provider_deep_link\":\"https://music.apple.com/us/song/harmony-cross-isrc/90101\",\"p_status\":\"listening\",\"p_visibility\":\"followers\",\"p_started_at\":\"$(date -u -v-2M '+%Y-%m-%dT%H:%M:%SZ')\",\"p_expires_at\":\"$presence_expires_at\"}" \
  "$smoke_tmp/presence.json"
rest_get "$conductor_token" \
  "listening_presence?select=profile_id,broadcast_id,canonical_track_id,status&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/follower-presence.json"
jq -e --arg profile "$collaborator_id" --arg track "$cross_isrc_track_id" 'length == 1 and .[0].profile_id == $profile and .[0].canonical_track_id == $track and .[0].status == "listening"' "$smoke_tmp/follower-presence.json" >/dev/null
listening_broadcast_id="$(jq -er '.[0].broadcast_id' "$smoke_tmp/follower-presence.json")"
rpc "$conductor_token" list_eavesdrop_broadcasts \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/eavesdrop-cross-provider.json"
jq -e --arg broadcast "$listening_broadcast_id" --arg host "$collaborator_id" '
  length == 1 and .[0].broadcast_id == $broadcast
  and .[0].host_profile_id == $host
  and .[0].source_provider == "apple_music"
  and .[0].viewer_provider == "spotify"
  and (.[] | .viewer_provider_track_id | length) > 0
' "$smoke_tmp/eavesdrop-cross-provider.json" >/dev/null
rpc "$conductor_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/active-eavesdrop-snapshot.json"
jq -e --arg broadcast "$listening_broadcast_id" --arg host "$collaborator_id" --arg track "$cross_isrc_track_id" '
  length == 1 and .[0].broadcast_id == $broadcast
  and .[0].host_profile_id == $host
  and (.[] | .host_display_name | length) > 0
  and .[0].status == "listening" and .[0].visibility == "followers"
  and .[0].canonical_track_id == $track
  and .[0].track_title == "Cross Provider Recording"
  and .[0].track_artist == "Harmony Identity"
  and .[0].track_album == "Original Album"
  and .[0].track_duration_ms == 180000
  and .[0].track_is_explicit == false
  and .[0].ended_at == null and .[0].effective_ended_at == null
  and .[0].ended_reason == null
  and .[0].source_provider == "apple_music"
  and .[0].source_provider_track_id == "harmony-cross-isrc-apple"
  and .[0].viewer_provider == "spotify"
  and (.[] | .viewer_provider_track_id | length) > 0
' "$smoke_tmp/active-eavesdrop-snapshot.json" >/dev/null
rpc "$conductor_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$(new_uuid)\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/missing-eavesdrop-snapshot.json"
[[ "$(jq 'length' "$smoke_tmp/missing-eavesdrop-snapshot.json")" -eq 0 ]]

# Reusing the same provider identity may change live consent without replacing
# the immutable track snapshot or notification target.
rpc "$collaborator_token" publish_listening_presence \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_provider_deep_link\":\"https://music.apple.com/us/song/harmony-cross-isrc/90101\",\"p_status\":\"paused\",\"p_visibility\":\"private\",\"p_started_at\":\"$(date -u -v-2M '+%Y-%m-%dT%H:%M:%SZ')\",\"p_expires_at\":\"$presence_expires_at\"}" \
  "$smoke_tmp/private-refreshed-presence.json"
[[ "$(jq -er 'if type == "array" then .[0].broadcast_id else .broadcast_id end' "$smoke_tmp/private-refreshed-presence.json")" == "$listening_broadcast_id" ]]
rpc "$conductor_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/private-eavesdrop-snapshot-viewer.json"
[[ "$(jq 'length' "$smoke_tmp/private-eavesdrop-snapshot-viewer.json")" -eq 0 ]]
rpc "$collaborator_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/private-eavesdrop-snapshot-owner.json"
jq -e --arg broadcast "$listening_broadcast_id" '
  length == 1 and .[0].broadcast_id == $broadcast
  and .[0].visibility == "private" and .[0].status == "paused"
  and .[0].track_title == "Cross Provider Recording"
' "$smoke_tmp/private-eavesdrop-snapshot-owner.json" >/dev/null
rpc "$collaborator_token" publish_listening_presence \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_provider_deep_link\":\"https://music.apple.com/us/song/harmony-cross-isrc/90101\",\"p_status\":\"listening\",\"p_visibility\":\"followers\",\"p_started_at\":\"$(date -u -v-2M '+%Y-%m-%dT%H:%M:%SZ')\",\"p_expires_at\":\"$presence_expires_at\"}" \
  "$smoke_tmp/restored-follower-presence.json"
[[ "$(jq -er 'if type == "array" then .[0].broadcast_id else .broadcast_id end' "$smoke_tmp/restored-follower-presence.json")" == "$listening_broadcast_id" ]]
rpc "$conductor_token" add_listening_broadcast_comment \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_body\":\"This transition is perfect.\"}" \
  "$smoke_tmp/eavesdrop-comment.json"
listening_comment_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/eavesdrop-comment.json")"
rpc "$conductor_token" toggle_listening_broadcast_reaction \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_kind\":\"headphones\"}" \
  "$smoke_tmp/eavesdrop-reaction.json"
[[ "$(jq -er '.' "$smoke_tmp/eavesdrop-reaction.json")" == "true" ]]
rest_get "$collaborator_token" \
  "social_notifications?select=kind,listening_broadcast_id,listening_broadcast_comment_id&listening_broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/eavesdrop-notifications.json"
jq -e --arg comment "$listening_comment_id" '
  any(.[]; .kind == "listening_broadcast_comment" and .listening_broadcast_comment_id == $comment)
  and any(.[]; .kind == "listening_broadcast_reaction")
' "$smoke_tmp/eavesdrop-notifications.json" >/dev/null
presence_refresh_expires_at="$(date -u -v+6M '+%Y-%m-%dT%H:%M:%SZ')"
rpc "$collaborator_token" publish_listening_presence \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_provider_deep_link\":\"https://music.apple.com/us/song/harmony-cross-isrc/90101\",\"p_status\":\"listening\",\"p_visibility\":\"followers\",\"p_started_at\":\"$(date -u -v-2M '+%Y-%m-%dT%H:%M:%SZ')\",\"p_expires_at\":\"$presence_refresh_expires_at\"}" \
  "$smoke_tmp/refreshed-presence.json"
rest_get "$collaborator_token" \
  "listening_presence?select=broadcast_id&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/refreshed-presence-id.json"
[[ "$(jq -er '.[0].broadcast_id' "$smoke_tmp/refreshed-presence-id.json")" == "$listening_broadcast_id" ]]
rpc "$collaborator_token" record_listening_history \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-smoke-apple-track\",\"p_played_at\":\"2020-01-01T12:00:00Z\",\"p_source\":\"manual\",\"p_visibility\":\"followers\",\"p_rating\":4.0}" \
  "$smoke_tmp/history.json"
history_entry_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/history.json")"
history_played_at="$(jq -er 'if type == "array" then .[0].played_at else .played_at end' "$smoke_tmp/history.json")"
rest_get "$conductor_token" \
  "listening_history_entries?select=profile_id,canonical_track_id&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/follower-history.json"
jq -e --arg profile "$collaborator_id" --arg track "$canonical_track_id" 'any(.[]; .profile_id == $profile and .canonical_track_id == $track)' "$smoke_tmp/follower-history.json" >/dev/null || {
  jq -c . "$smoke_tmp/follower-history.json" >&2
  exit 1
}
rest_get "$conductor_token" \
  "listening_history_entries?select=id,profile_id,played_at,source,visibility,rating,canonical_tracks(title,artist,album,duration_ms,artwork_url,is_explicit),profiles(display_name)&id=eq.$history_entry_id" \
  "$smoke_tmp/history-detail.json"
jq -e 'length == 1 and .[0].rating == 4.0 and .[0].canonical_tracks.title == "Harmony Smoke Track" and (.[] | .profiles.display_name | length) > 0' "$smoke_tmp/history-detail.json" >/dev/null || {
  jq -c . "$smoke_tmp/history-detail.json" >&2
  exit 1
}
rest_get "$conductor_token" \
  "social_activity_events?select=id,kind,actor_id,diary_entry_id,review_id&diary_entry_id=eq.$history_entry_id" \
  "$smoke_tmp/manual-diary-activity.json"
jq -e --arg actor "$collaborator_id" --arg entry "$history_entry_id" 'length == 1 and .[0].kind == "diary_logged" and .[0].actor_id == $actor and .[0].diary_entry_id == $entry and .[0].review_id == null' "$smoke_tmp/manual-diary-activity.json" >/dev/null || {
  jq -c . "$smoke_tmp/manual-diary-activity.json" >&2
  exit 1
}
rpc "$collaborator_token" record_listening_history \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-smoke-apple-track\",\"p_played_at\":\"$history_played_at\",\"p_source\":\"harmony_room\",\"p_visibility\":\"followers\"}" \
  "$smoke_tmp/harmony-room-history.json"
harmony_room_history_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/harmony-room-history.json")"
rest_get "$conductor_token" \
  "social_activity_events?select=id&diary_entry_id=eq.$harmony_room_history_id" \
  "$smoke_tmp/harmony-room-activity.json"
[[ "$(jq 'length' "$smoke_tmp/harmony-room-activity.json")" -eq 0 ]]

stage="independent track subject state and diary rating"
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=profile_id,canonical_track_id,has_listened,default_rating,is_loved,want_to_listen&canonical_track_id=eq.$canonical_track_id" \
  "$smoke_tmp/initial-track-subject-state.json"
jq -e --arg profile "$collaborator_id" 'length == 1 and .[0].profile_id == $profile and .[0].has_listened == true and .[0].default_rating == 4.0 and .[0].is_loved == false and .[0].want_to_listen == false' "$smoke_tmp/initial-track-subject-state.json" >/dev/null
rest_get "$conductor_token" \
  "profile_track_subject_states?select=profile_id&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/foreign-track-subject-state.json"
[[ "$(jq 'length' "$smoke_tmp/foreign-track-subject-state.json")" -eq 0 ]]
unauthorized_diary_rating_status="$(rpc_status "$conductor_token" set_listening_diary_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_rating\":1.0}" \
  "$smoke_tmp/unauthorized-diary-rating.json")"
[[ "$unauthorized_diary_rating_status" == "400" || "$unauthorized_diary_rating_status" == "404" ]]
invalid_diary_rating_status="$(rpc_status "$collaborator_token" set_listening_diary_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_rating\":4.2}" \
  "$smoke_tmp/invalid-diary-rating.json")"
[[ "$invalid_diary_rating_status" == "400" ]]
rpc "$collaborator_token" set_listening_diary_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_rating\":4.5}" \
  "$smoke_tmp/updated-diary-rating.json"
rest_get "$collaborator_token" \
  "listening_history_entries?select=id,rating&id=eq.$history_entry_id" \
  "$smoke_tmp/diary-rating-snapshot.json"
jq -e 'length == 1 and .[0].rating == 4.5' "$smoke_tmp/diary-rating-snapshot.json" >/dev/null
rpc "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_has_listened\":true,\"p_default_rating\":3.5,\"p_is_loved\":true,\"p_want_to_listen\":true}" \
  "$smoke_tmp/updated-track-subject-state.json"
jq -e '(if type == "array" then .[0] else . end) | .has_listened == true and .default_rating == 3.5 and .is_loved == true and .want_to_listen == false' "$smoke_tmp/updated-track-subject-state.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_history_entries?select=id,rating&id=eq.$history_entry_id" \
  "$smoke_tmp/independent-diary-rating.json"
jq -e 'length == 1 and .[0].rating == 4.5' "$smoke_tmp/independent-diary-rating.json" >/dev/null
rpc "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":false,\"p_want_to_listen\":true}" \
  "$smoke_tmp/want-to-listen-state.json"
jq -e '(if type == "array" then .[0] else . end) | .has_listened == false and .default_rating == null and .is_loved == false and .want_to_listen == true' "$smoke_tmp/want-to-listen-state.json" >/dev/null
clear_listened_with_history_status="$(rpc_status "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":true,\"p_want_to_listen\":false}" \
  "$smoke_tmp/clear-listened-with-history.json")"
[[ "$clear_listened_with_history_status" == "400" ]]

stage="owner diary keyset pagination"
rpc "$collaborator_token" record_listening_history \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-smoke-apple-track\",\"p_played_at\":\"$history_played_at\",\"p_source\":\"manual\",\"p_visibility\":\"private\",\"p_is_relisten\":true,\"p_tags\":[\"same-time\"]}" \
  "$smoke_tmp/tied-diary-entry.json"
tied_history_entry_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/tied-diary-entry.json")"
expected_first_tied_id="$(printf '%s\n%s\n' "$history_entry_id" "$tied_history_entry_id" | LC_ALL=C sort -r | head -1)"
expected_second_tied_id="$(printf '%s\n%s\n' "$history_entry_id" "$tied_history_entry_id" | LC_ALL=C sort | head -1)"
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":1}' \
  "$smoke_tmp/diary-first-page.json"
first_page_id="$(jq -er '.[0].id' "$smoke_tmp/diary-first-page.json")"
first_page_played_at="$(jq -er '.[0].played_at' "$smoke_tmp/diary-first-page.json")"
[[ "$first_page_id" == "$expected_first_tied_id" ]]
jq -e 'length == 1 and (.[0] | keys | sort) == ["canonical_tracks","id","is_relisten","played_at","profile_id","profiles","rating","review_id","source","tags","visibility"]' "$smoke_tmp/diary-first-page.json" >/dev/null
rest_get "$collaborator_token" \
  "rpc/list_my_listening_diary?p_limit=1&select=id,canonical_tracks,profiles" \
  "$smoke_tmp/diary-client-shape.json"
jq -e --arg entry "$expected_first_tied_id" --arg track "$canonical_track_id" '. | length == 1 and .[0].id == $entry and .[0].canonical_tracks.id == $track and .[0].canonical_tracks.title == "Harmony Smoke Track" and (.[] | .profiles.display_name | length) > 0' "$smoke_tmp/diary-client-shape.json" >/dev/null
rpc "$collaborator_token" list_my_listening_diary \
  "{\"p_before_played_at\":\"$first_page_played_at\",\"p_before_id\":\"$first_page_id\",\"p_limit\":2}" \
  "$smoke_tmp/diary-second-page.json"
jq -e --arg second "$expected_second_tied_id" 'length >= 1 and .[0].id == $second' "$smoke_tmp/diary-second-page.json" >/dev/null
rpc "$conductor_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":50}' \
  "$smoke_tmp/foreign-diary-page.json"
[[ "$(jq 'length' "$smoke_tmp/foreign-diary-page.json")" -eq 0 ]]
partial_diary_cursor_status="$(rpc_status "$collaborator_token" list_my_listening_diary \
  "{\"p_before_played_at\":\"$first_page_played_at\",\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/partial-diary-cursor.json")"
[[ "$partial_diary_cursor_status" == "400" ]]

rpc "$collaborator_token" record_listening_history \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-smoke-apple-track\",\"p_played_at\":\"$history_played_at\",\"p_source\":\"manual\",\"p_visibility\":\"private\",\"p_is_relisten\":true,\"p_tags\":[\"same-time\"]}" \
  "$smoke_tmp/second-tied-relisten.json"
second_tied_relisten_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/second-tied-relisten.json")"
rpc "$collaborator_token" record_listening_history \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-smoke-apple-track\",\"p_played_at\":\"$history_played_at\",\"p_source\":\"manual\",\"p_visibility\":\"private\",\"p_is_relisten\":false,\"p_tags\":[\"same-time\"]}" \
  "$smoke_tmp/ordinary-same-time-diary.json"
relisten_ids_sorted="$(printf '%s\n%s\n' "$tied_history_entry_id" "$second_tied_relisten_id" | LC_ALL=C sort)"
expected_oldest_relisten_id="$(printf '%s\n' "$relisten_ids_sorted" | head -1)"
expected_newest_relisten_id="$(printf '%s\n' "$relisten_ids_sorted" | tail -1)"
rpc "$collaborator_token" search_my_listening_diary_v2 \
  '{"p_query":"same-time","p_scope":"relistens","p_sort_order":"oldest","p_cursor_played_at":null,"p_cursor_id":null,"p_limit":1}' \
  "$smoke_tmp/diary-browse-oldest-first.json"
jq -e --arg entry "$expected_oldest_relisten_id" 'length == 1 and .[0].id == $entry' \
  "$smoke_tmp/diary-browse-oldest-first.json" >/dev/null
rpc "$collaborator_token" search_my_listening_diary_v2 \
  "{\"p_query\":\"same-time\",\"p_scope\":\"relistens\",\"p_sort_order\":\"oldest\",\"p_cursor_played_at\":\"$history_played_at\",\"p_cursor_id\":\"$expected_oldest_relisten_id\",\"p_limit\":2}" \
  "$smoke_tmp/diary-browse-oldest-second.json"
jq -e --arg entry "$expected_newest_relisten_id" 'length == 1 and .[0].id == $entry' \
  "$smoke_tmp/diary-browse-oldest-second.json" >/dev/null
rpc "$collaborator_token" search_my_listening_diary_v2 \
  '{"p_query":"same-time","p_scope":"relistens","p_sort_order":"newest","p_cursor_played_at":null,"p_cursor_id":null,"p_limit":1}' \
  "$smoke_tmp/diary-browse-newest-first.json"
jq -e --arg entry "$expected_newest_relisten_id" 'length == 1 and .[0].id == $entry' \
  "$smoke_tmp/diary-browse-newest-first.json" >/dev/null
rpc "$collaborator_token" search_my_listening_diary_v2 \
  "{\"p_query\":\"same-time\",\"p_scope\":\"relistens\",\"p_sort_order\":\"newest\",\"p_cursor_played_at\":\"$history_played_at\",\"p_cursor_id\":\"$expected_newest_relisten_id\",\"p_limit\":2}" \
  "$smoke_tmp/diary-browse-newest-second.json"
jq -e --arg entry "$expected_oldest_relisten_id" 'length == 1 and .[0].id == $entry' \
  "$smoke_tmp/diary-browse-newest-second.json" >/dev/null
rpc "$conductor_token" search_my_listening_diary_v2 \
  '{"p_query":null,"p_scope":"all","p_sort_order":"newest","p_cursor_played_at":null,"p_cursor_id":null,"p_limit":50}' \
  "$smoke_tmp/other-owner-diary-browse.json"
[[ "$(jq 'length' "$smoke_tmp/other-owner-diary-browse.json")" -eq 0 ]]
invalid_diary_browse_scope_status="$(rpc_status "$collaborator_token" search_my_listening_diary_v2 \
  '{"p_query":null,"p_scope":"everything","p_sort_order":"newest","p_cursor_played_at":null,"p_cursor_id":null,"p_limit":50}' \
  "$smoke_tmp/invalid-diary-browse-scope.json")"
[[ "$invalid_diary_browse_scope_status" == "400" ]]

stage="follower music reviews"
rpc "$collaborator_token" create_music_review \
  "{\"p_subject_kind\":\"track\",\"p_canonical_track_id\":\"$canonical_track_id\",\"p_provider\":\"apple_music\",\"p_provider_subject_id\":null,\"p_rating\":4.5,\"p_body\":\"A great Harmony smoke review.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":true,\"p_is_loved\":true}" \
  "$smoke_tmp/review.json"
review_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/review.json")"
rpc "$collaborator_token" get_my_active_music_review \
  "{\"p_subject_kind\":\"track\",\"p_canonical_track_id\":\"$canonical_track_id\",\"p_canonical_album_id\":null}" \
  "$smoke_tmp/my-active-track-review.json"
jq -e --arg review "$review_id" 'length == 1 and .[0].id == $review' "$smoke_tmp/my-active-track-review.json" >/dev/null
rpc "$conductor_token" get_my_active_music_review \
  "{\"p_subject_kind\":\"track\",\"p_canonical_track_id\":\"$canonical_track_id\",\"p_canonical_album_id\":null}" \
  "$smoke_tmp/foreign-active-track-review.json"
[[ "$(jq 'length' "$smoke_tmp/foreign-active-track-review.json")" -eq 0 ]]
rest_get "$collaborator_token" \
  "listening_history_entries?select=id&canonical_track_id=eq.$canonical_track_id&source=eq.manual" \
  "$smoke_tmp/duplicate-review-diary-before.json"
duplicate_review_diary_count="$(jq 'length' "$smoke_tmp/duplicate-review-diary-before.json")"
duplicate_track_review_status="$(rpc_status "$collaborator_token" create_track_review_with_optional_diary \
  "{\"p_canonical_track_id\":\"$canonical_track_id\",\"p_rating\":4.0,\"p_body\":\"A duplicate current opinion.\",\"p_review_visibility\":\"private\",\"p_diary_played_at\":\"$history_played_at\",\"p_diary_visibility\":\"private\",\"p_is_relisten\":true,\"p_tags\":[\"duplicate-attempt\"],\"p_diary_rating\":4.0}" \
  "$smoke_tmp/duplicate-track-review.json")"
[[ "$duplicate_track_review_status" == "409" ]]
jq -e '.details == "music_review_already_exists"' "$smoke_tmp/duplicate-track-review.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_history_entries?select=id&canonical_track_id=eq.$canonical_track_id&source=eq.manual" \
  "$smoke_tmp/duplicate-review-diary-after.json"
[[ "$(jq 'length' "$smoke_tmp/duplicate-review-diary-after.json")" -eq "$duplicate_review_diary_count" ]]
rest_get "$conductor_token" \
  "music_reviews?select=id,profile_id,subject_kind,subject_title,subject_artist,rating,contains_spoilers,is_loved,body&id=eq.$review_id" \
  "$smoke_tmp/follower-review.json"
jq -e --arg profile "$collaborator_id" 'length == 1 and .[0].profile_id == $profile and .[0].subject_kind == "track" and .[0].subject_title == "Harmony Smoke Track" and .[0].rating == 4.5 and .[0].contains_spoilers == true and .[0].is_loved == true' "$smoke_tmp/follower-review.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=has_listened,default_rating,is_loved,want_to_listen&canonical_track_id=eq.$canonical_track_id" \
  "$smoke_tmp/review-created-track-state.json"
jq -e 'length == 1 and .[0].has_listened == true and .[0].default_rating == 4.5 and .[0].is_loved == true and .[0].want_to_listen == false' "$smoke_tmp/review-created-track-state.json" >/dev/null

stage="following activity keyset and current visibility"
rpc "$conductor_token" list_following_activity \
  '{"p_before_published_at":null,"p_before_id":null,"p_limit":1}' \
  "$smoke_tmp/activity-first-page.json"
activity_first_id="$(jq -er '.[0].id' "$smoke_tmp/activity-first-page.json")"
activity_first_published_at="$(jq -er '.[0].published_at' "$smoke_tmp/activity-first-page.json")"
jq -e --arg review "$review_id" 'length == 1 and .[0].kind == "review_published" and .[0].review_id == $review' "$smoke_tmp/activity-first-page.json" >/dev/null
rpc "$conductor_token" list_following_activity \
  "{\"p_before_published_at\":\"$activity_first_published_at\",\"p_before_id\":\"$activity_first_id\",\"p_limit\":10}" \
  "$smoke_tmp/activity-second-page.json"
jq -e --arg entry "$history_entry_id" 'length == 1 and .[0].kind == "diary_logged" and .[0].diary_entry_id == $entry' "$smoke_tmp/activity-second-page.json" >/dev/null
rpc "$collaborator_token" list_following_activity \
  '{"p_before_published_at":null,"p_before_id":null,"p_limit":10}' \
  "$smoke_tmp/own-activity-page.json"
jq -e 'length == 2' "$smoke_tmp/own-activity-page.json" >/dev/null
partial_activity_cursor_status="$(rpc_status "$conductor_token" list_following_activity \
  "{\"p_before_published_at\":\"$activity_first_published_at\",\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/partial-activity-cursor.json")"
[[ "$partial_activity_cursor_status" == "400" ]]
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":4.5,\"p_body\":\"A great Harmony smoke review.\",\"p_visibility\":\"private\",\"p_contains_spoilers\":true,\"p_is_loved\":true}" \
  "$smoke_tmp/private-review.json"
rest_get "$conductor_token" \
  "social_activity_events?select=id&review_id=eq.$review_id" \
  "$smoke_tmp/private-review-activity.json"
[[ "$(jq 'length' "$smoke_tmp/private-review-activity.json")" -eq 0 ]]
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":4.5,\"p_body\":\"A great Harmony smoke review.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":true,\"p_is_loved\":true}" \
  "$smoke_tmp/republished-review.json"
rest_get "$conductor_token" \
  "social_activity_events?select=id&review_id=eq.$review_id" \
  "$smoke_tmp/republished-review-activity.json"
jq -e --arg event "$activity_first_id" 'length == 1 and .[0].id == $event' "$smoke_tmp/republished-review-activity.json" >/dev/null

stage="owner diary editing and review linkage"
unauthorized_diary_update_status="$(rpc_status "$conductor_token" update_listening_diary_entry \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"private\",\"p_is_relisten\":false,\"p_tags\":[],\"p_review_id\":null}" \
  "$smoke_tmp/unauthorized-diary-update.json")"
[[ "$unauthorized_diary_update_status" == "400" || "$unauthorized_diary_update_status" == "404" ]]
rpc "$collaborator_token" update_listening_diary_entry \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"followers\",\"p_is_relisten\":true,\"p_tags\":[\" Road Trip \",\"road trip\",\"NIGHT\"],\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/diary-update.json"
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/updated-diary.json"
jq -e --arg entry "$history_entry_id" --arg review "$review_id" 'map(select(.id == $entry)) | length == 1 and .[0].source == "manual" and .[0].visibility == "followers" and .[0].is_relisten == true and .[0].tags == ["road trip", "night"] and .[0].review_id == $review' "$smoke_tmp/updated-diary.json" >/dev/null
rpc "$collaborator_token" search_my_listening_diary_v2 \
  '{"p_query":null,"p_scope":"linked_opinions","p_sort_order":"newest","p_cursor_played_at":null,"p_cursor_id":null,"p_limit":50}' \
  "$smoke_tmp/diary-browse-linked-opinions.json"
jq -e --arg entry "$history_entry_id" --arg review "$review_id" \
  'length == 1 and .[0].id == $entry and .[0].review_id == $review' \
  "$smoke_tmp/diary-browse-linked-opinions.json" >/dev/null

stage="Diary review-link least privilege"
rest_get "$conductor_token" \
  "listening_history_entries?select=id,visibility&id=eq.$history_entry_id" \
  "$smoke_tmp/direct-diary-safe-columns.json"
jq -e --arg entry "$history_entry_id" 'length == 1 and .[0].id == $entry and .[0].visibility == "followers"' "$smoke_tmp/direct-diary-safe-columns.json" >/dev/null
direct_diary_link_status="$(rest_get_status "$conductor_token" \
  "listening_history_entries?select=id,review_id&id=eq.$history_entry_id" \
  "$smoke_tmp/direct-diary-link-forbidden.json")"
[[ "$direct_diary_link_status" == "401" || "$direct_diary_link_status" == "403" ]]
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":4.5,\"p_body\":\"A great Harmony smoke review.\",\"p_visibility\":\"private\",\"p_contains_spoilers\":true,\"p_is_loved\":true}" \
  "$smoke_tmp/private-linked-review.json"
rpc "$conductor_token" list_profile_listening_diary \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_played_at\":null,\"p_before_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/viewer-masked-profile-diary.json"
jq -e --arg entry "$history_entry_id" 'map(select(.id == $entry)) | length == 1 and .[0].review_id == null' "$smoke_tmp/viewer-masked-profile-diary.json" >/dev/null
rpc "$conductor_token" list_visible_listening_diary_entries \
  "{\"p_entry_ids\":[\"$history_entry_id\"]}" \
  "$smoke_tmp/viewer-masked-activity-diary.json"
jq -e --arg entry "$history_entry_id" 'length == 1 and .[0].id == $entry and .[0].review_id == null' "$smoke_tmp/viewer-masked-activity-diary.json" >/dev/null
rpc "$collaborator_token" list_profile_listening_diary \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_played_at\":null,\"p_before_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/owner-linked-profile-diary.json"
jq -e --arg entry "$history_entry_id" --arg review "$review_id" 'map(select(.id == $entry)) | length == 1 and .[0].review_id == $review' "$smoke_tmp/owner-linked-profile-diary.json" >/dev/null
oversized_diary_hydration_status="$(rpc_status "$conductor_token" list_visible_listening_diary_entries \
  '{"p_entry_ids":null}' \
  "$smoke_tmp/invalid-diary-hydration.json")"
[[ "$oversized_diary_hydration_status" == "400" ]]
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":4.5,\"p_body\":\"A great Harmony smoke review.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":true,\"p_is_loved\":true}" \
  "$smoke_tmp/restored-linked-review.json"
unauthorized_atomic_diary_update_status="$(rpc_status "$conductor_token" update_listening_diary_entry_with_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"private\",\"p_is_relisten\":false,\"p_tags\":[],\"p_review_id\":null,\"p_rating\":1.0}" \
  "$smoke_tmp/unauthorized-atomic-diary-update.json")"
[[ "$unauthorized_atomic_diary_update_status" == "400" || "$unauthorized_atomic_diary_update_status" == "404" ]]
invalid_atomic_diary_rating_status="$(rpc_status "$collaborator_token" update_listening_diary_entry_with_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"followers\",\"p_is_relisten\":false,\"p_tags\":[\"atomic\"],\"p_review_id\":\"$review_id\",\"p_rating\":4.2}" \
  "$smoke_tmp/invalid-atomic-diary-rating.json")"
[[ "$invalid_atomic_diary_rating_status" == "400" ]]
rpc "$collaborator_token" update_listening_diary_entry_with_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"followers\",\"p_is_relisten\":false,\"p_tags\":[\" Atomic \",\"atomic\",\"LIVE\"],\"p_review_id\":\"$review_id\",\"p_rating\":null}" \
  "$smoke_tmp/atomic-diary-rating-clear.json"
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/atomic-diary-rating-cleared.json"
jq -e --arg entry "$history_entry_id" --arg review "$review_id" 'map(select(.id == $entry)) | length == 1 and .[0].visibility == "followers" and .[0].is_relisten == false and .[0].tags == ["atomic", "live"] and .[0].review_id == $review and .[0].rating == null' "$smoke_tmp/atomic-diary-rating-cleared.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=default_rating&canonical_track_id=eq.$canonical_track_id" \
  "$smoke_tmp/atomic-default-rating-cleared.json"
jq -e 'length == 1 and .[0].default_rating == null' "$smoke_tmp/atomic-default-rating-cleared.json" >/dev/null
rpc "$collaborator_token" update_listening_diary_entry_with_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"followers\",\"p_is_relisten\":true,\"p_tags\":[\"Atomic\",\"NIGHT\"],\"p_review_id\":\"$review_id\",\"p_rating\":2.5}" \
  "$smoke_tmp/atomic-diary-update.json"
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/atomically-updated-diary.json"
jq -e --arg entry "$history_entry_id" --arg review "$review_id" 'map(select(.id == $entry)) | length == 1 and .[0].visibility == "followers" and .[0].is_relisten == true and .[0].tags == ["atomic", "night"] and .[0].review_id == $review and .[0].rating == 2.5' "$smoke_tmp/atomically-updated-diary.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=default_rating,is_loved&canonical_track_id=eq.$canonical_track_id" \
  "$smoke_tmp/atomic-default-rating.json"
jq -e 'length == 1 and .[0].default_rating == 2.5 and .[0].is_loved == true' "$smoke_tmp/atomic-default-rating.json" >/dev/null

stage="owner track-state shelf keyset pagination"
rpc "$collaborator_token" list_my_track_subject_states \
  '{"p_before_updated_at":null,"p_before_canonical_track_id":null,"p_limit":1}' \
  "$smoke_tmp/track-state-first-page.json"
track_state_first_id="$(jq -er '.[0].canonical_track_id' "$smoke_tmp/track-state-first-page.json")"
track_state_first_updated_at="$(jq -er '.[0].updated_at' "$smoke_tmp/track-state-first-page.json")"
[[ "$track_state_first_id" == "$canonical_track_id" ]]
rpc "$collaborator_token" list_my_track_subject_states \
  "{\"p_before_updated_at\":\"$track_state_first_updated_at\",\"p_before_canonical_track_id\":\"$track_state_first_id\",\"p_limit\":10}" \
  "$smoke_tmp/track-state-second-page.json"
jq -e --arg first "$track_state_first_id" --arg expected "$spotify_url_track_id" 'length == 1 and .[0].canonical_track_id != $first and .[0].canonical_track_id == $expected' "$smoke_tmp/track-state-second-page.json" >/dev/null
rpc "$conductor_token" list_my_track_subject_states \
  '{"p_before_updated_at":null,"p_before_canonical_track_id":null,"p_limit":50}' \
  "$smoke_tmp/foreign-track-state-page.json"
[[ "$(jq 'length' "$smoke_tmp/foreign-track-state-page.json")" -eq 0 ]]
partial_track_state_cursor_status="$(rpc_status "$collaborator_token" list_my_track_subject_states \
  "{\"p_before_updated_at\":\"$track_state_first_updated_at\",\"p_before_canonical_track_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/partial-track-state-cursor.json")"
[[ "$partial_track_state_cursor_status" == "400" ]]
oversized_track_state_page_status="$(rpc_status "$collaborator_token" list_my_track_subject_states \
  '{"p_before_updated_at":null,"p_before_canonical_track_id":null,"p_limit":101}' \
  "$smoke_tmp/oversized-track-state-page.json")"
[[ "$oversized_track_state_page_status" == "400" ]]
stage="first follower publication is idempotent"
rpc "$collaborator_token" update_listening_diary_entry \
  "{\"p_entry_id\":\"$tied_history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"followers\",\"p_is_relisten\":true,\"p_tags\":[\"same-time\"],\"p_review_id\":null}" \
  "$smoke_tmp/published-tied-diary.json"
rest_get "$conductor_token" \
  "social_activity_events?select=id&diary_entry_id=eq.$tied_history_entry_id" \
  "$smoke_tmp/published-tied-diary-activity.json"
tied_activity_id="$(jq -er '.[0].id' "$smoke_tmp/published-tied-diary-activity.json")"
rpc "$collaborator_token" update_listening_diary_entry \
  "{\"p_entry_id\":\"$tied_history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"private\",\"p_is_relisten\":true,\"p_tags\":[\"same-time\"],\"p_review_id\":null}" \
  "$smoke_tmp/private-tied-diary.json"
rest_get "$conductor_token" \
  "social_activity_events?select=id&diary_entry_id=eq.$tied_history_entry_id" \
  "$smoke_tmp/private-tied-diary-activity.json"
[[ "$(jq 'length' "$smoke_tmp/private-tied-diary-activity.json")" -eq 0 ]]
rpc "$collaborator_token" update_listening_diary_entry \
  "{\"p_entry_id\":\"$tied_history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"followers\",\"p_is_relisten\":true,\"p_tags\":[\"same-time\"],\"p_review_id\":null}" \
  "$smoke_tmp/republished-tied-diary.json"
rest_get "$conductor_token" \
  "social_activity_events?select=id&diary_entry_id=eq.$tied_history_entry_id" \
  "$smoke_tmp/republished-tied-diary-activity.json"
jq -e --arg event "$tied_activity_id" 'length == 1 and .[0].id == $event' "$smoke_tmp/republished-tied-diary-activity.json" >/dev/null
stage="owner diary editing and review linkage"
invalid_album_link_status="$(rpc_status "$collaborator_token" create_music_review \
  '{"p_subject_kind":"album","p_provider":"spotify","p_provider_subject_id":"spotify:album:invalid","p_subject_title":"Invalid Link Album","p_subject_deep_link":"https://example.com/not-spotify","p_rating":3.0}' \
  "$smoke_tmp/invalid-album-link.json")"
[[ "$invalid_album_link_status" == "400" ]]
rpc "$collaborator_token" create_music_review \
  '{"p_subject_kind":"album","p_provider":"spotify","p_provider_subject_id":"spotify:album:harmony-smoke","p_subject_title":"Harmony Smoke Album","p_subject_artist":"Harmony Test Artist","p_subject_artwork_url":"https://example.com/harmony-smoke.jpg","p_subject_deep_link":"https://open.spotify.com/album/harmony-smoke","p_rating":4.0,"p_body":"An album diary entry.","p_visibility":"followers","p_contains_spoilers":false}' \
  "$smoke_tmp/album-review.json"
album_review_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/album-review.json")"
rest_get "$conductor_token" \
  "music_reviews?select=id,subject_kind,canonical_album_id,subject_title,subject_artist,subject_deep_link&id=eq.$album_review_id" \
  "$smoke_tmp/follower-album-review.json"
jq -e 'length == 1 and .[0].subject_kind == "album" and .[0].subject_title == "Harmony Smoke Album" and .[0].subject_artist == "Harmony Test Artist"' "$smoke_tmp/follower-album-review.json" >/dev/null
album_canonical_id="$(jq -er '.[0].canonical_album_id' "$smoke_tmp/follower-album-review.json")"
rest_get "$conductor_token" \
  "music_reviews?select=id,canonical_album_id,canonical_albums(id,title,artist,release_date,upc,album_type,total_tracks,artwork_url,provider_albums(provider,provider_album_id,storefront,deep_link,availability,identity_basis))&id=eq.$album_review_id" \
  "$smoke_tmp/swift-shaped-canonical-album-review.json"
jq -e --arg album "$album_canonical_id" 'length == 1 and .[0].canonical_album_id == $album and .[0].canonical_albums.id == $album and .[0].canonical_albums.provider_albums[0].provider_album_id == "spotify:album:harmony-smoke"' "$smoke_tmp/swift-shaped-canonical-album-review.json" >/dev/null
rest_get "$conductor_token" \
  "provider_albums?select=canonical_album_id,provider,provider_album_id,storefront,identity_basis&canonical_album_id=eq.$album_canonical_id" \
  "$smoke_tmp/legacy-album-provider-mapping.json"
jq -e --arg album "$album_canonical_id" 'length == 1 and .[0].canonical_album_id == $album and .[0].provider == "spotify" and .[0].provider_album_id == "spotify:album:harmony-smoke" and .[0].storefront == "global" and .[0].identity_basis == "provider"' "$smoke_tmp/legacy-album-provider-mapping.json" >/dev/null
rpc "$collaborator_token" resolve_harmony_album \
  '{"p_provider":"spotify","p_provider_id":"spotify:album:harmony-smoke","p_title":"Changed snapshot title","p_artist":null,"p_artwork_url":null,"p_deep_link":"https://open.spotify.com/album/harmony-smoke"}' \
  "$smoke_tmp/resolved-legacy-album.json"
[[ "$(jq -er '.' "$smoke_tmp/resolved-legacy-album.json")" == "$album_canonical_id" ]]

stage="canonical album evidence boundaries"
invalid_album_upc_status="$(rpc_status "$collaborator_token" resolve_harmony_album_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:album:harmony-invalid-upc","p_title":"Invalid UPC","p_artist":"Harmony Test Artist","p_artwork_url":null,"p_deep_link":"https://open.spotify.com/album/harmony-invalid-upc","p_upc":"not-a-upc","p_release_date":null,"p_total_tracks":null,"p_album_type":"album","p_storefront":"global"}' \
  "$smoke_tmp/invalid-album-upc.json")"
[[ "$invalid_album_upc_status" == "400" ]]
forged_album_upc_status="$(rpc_status "$collaborator_token" resolve_harmony_album_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:album:harmony-upc","p_title":"UPC Evidence Album","p_artist":"Harmony Test Artist","p_artwork_url":null,"p_deep_link":"https://open.spotify.com/album/harmony-upc","p_upc":"123456789012","p_release_date":"2026-08-03","p_total_tracks":8,"p_album_type":"album","p_storefront":"global"}' \
  "$smoke_tmp/forged-album-upc.json")"
[[ "$forged_album_upc_status" == "403" ]]
jq -e '.details == "album_upc_attestation_required"' "$smoke_tmp/forged-album-upc.json" >/dev/null
rpc "$collaborator_token" resolve_harmony_album_v2 \
  '{"p_provider":"spotify","p_provider_id":"spotify:album:harmony-canonical-only","p_title":"Canonical-only Album","p_artist":"Harmony Test Artist","p_artwork_url":null,"p_deep_link":"https://open.spotify.com/album/harmony-canonical-only","p_upc":null,"p_release_date":"2026-08-03","p_total_tracks":8,"p_album_type":"album","p_storefront":"global"}' \
  "$smoke_tmp/canonical-only-album.json"
canonical_only_album_id="$(jq -er '.' "$smoke_tmp/canonical-only-album.json")"
rpc "$collaborator_token" resolve_harmony_album_v2 \
  '{"p_provider":"apple_music","p_provider_id":"harmony-title-only-apple","p_title":"Harmony Smoke Album","p_artist":"Harmony Test Artist","p_artwork_url":null,"p_deep_link":"https://music.apple.com/us/album/harmony-smoke-album/harmony-title-only-apple","p_upc":null,"p_release_date":null,"p_total_tracks":null,"p_album_type":"album","p_storefront":"us"}' \
  "$smoke_tmp/apple-title-only-album.json"
apple_title_only_album_id="$(jq -er '.' "$smoke_tmp/apple-title-only-album.json")"
[[ "$apple_title_only_album_id" != "$album_canonical_id" ]]
rpc "$conductor_token" list_canonical_album_reviews \
  "{\"p_canonical_album_id\":\"$album_canonical_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/canonical-album-reviews.json"
jq -e --arg review "$album_review_id" 'any(.[]; .id == $review and .canonical_album_id != null)' "$smoke_tmp/canonical-album-reviews.json" >/dev/null
rpc "$collaborator_token" create_music_review \
  "{\"p_subject_kind\":\"album\",\"p_canonical_album_id\":\"$canonical_only_album_id\",\"p_rating\":4.5,\"p_body\":\"Canonical-only review.\",\"p_visibility\":\"private\"}" \
  "$smoke_tmp/canonical-only-album-review.json"
canonical_only_review_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/canonical-only-album-review.json")"
jq -e --arg album "$canonical_only_album_id" '(if type == "array" then .[0] else . end) | .canonical_album_id == $album' "$smoke_tmp/canonical-only-album-review.json" >/dev/null
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$canonical_only_review_id\"}" \
  "$smoke_tmp/deleted-canonical-only-album-review.json"

stage="album review synchronization and independent snapshots"
# Saving a canonical album review establishes current subject state. Soft
# deletion retains that state; it does not roll the owner backward.
rest_get "$collaborator_token" \
  "profile_album_subject_states?select=profile_id,canonical_album_id,has_listened,default_rating,is_loved,want_to_listen&canonical_album_id=in.($album_canonical_id,$canonical_only_album_id)" \
  "$smoke_tmp/album-review-synchronized-state.json"
jq -e --arg album "$album_canonical_id" --arg canonical_only "$canonical_only_album_id" '
  length == 2
  and any(.[]; .canonical_album_id == $album and .has_listened == true and .default_rating == 4.0 and .is_loved == false and .want_to_listen == false)
  and any(.[]; .canonical_album_id == $canonical_only and .has_listened == true and .default_rating == 4.5 and .is_loved == false and .want_to_listen == false)
' "$smoke_tmp/album-review-synchronized-state.json" >/dev/null
clear_listened_with_album_review_status="$(rpc_status "$collaborator_token" set_my_album_subject_state \
  "{\"p_canonical_album_id\":\"$album_canonical_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":false,\"p_want_to_listen\":false}" \
  "$smoke_tmp/clear-listened-with-album-review.json")"
[[ "$clear_listened_with_album_review_status" == "400" ]]
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$album_review_id\",\"p_rating\":3.5,\"p_body\":\"An updated album diary entry.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":true}" \
  "$smoke_tmp/updated-album-review.json"
rest_get "$collaborator_token" \
  "profile_album_subject_states?select=has_listened,default_rating,is_loved,want_to_listen&canonical_album_id=eq.$album_canonical_id" \
  "$smoke_tmp/updated-album-review-state.json"
jq -e 'length == 1 and .[0].has_listened == true and .[0].default_rating == 3.5 and .[0].is_loved == true and .[0].want_to_listen == false' "$smoke_tmp/updated-album-review-state.json" >/dev/null
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$album_review_id\",\"p_rating\":null,\"p_body\":\"A written-only album review.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":true}" \
  "$smoke_tmp/unrated-album-review.json"
rpc "$collaborator_token" get_canonical_album_state_aggregate \
  "{\"p_canonical_album_id\":\"$album_canonical_id\"}" \
  "$smoke_tmp/unrated-album-review-aggregate.json"
jq -e 'length == 1 and .[0].rating_count == 0 and .[0].average_rating == null and .[0].listened_count == 1 and .[0].loved_count == 1' \
  "$smoke_tmp/unrated-album-review-aggregate.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_album_subject_states?select=has_listened,default_rating,is_loved&canonical_album_id=eq.$album_canonical_id" \
  "$smoke_tmp/unrated-album-subject-state.json"
jq -e 'length == 1 and .[0].has_listened == true and .[0].default_rating == null and .[0].is_loved == true' \
  "$smoke_tmp/unrated-album-subject-state.json" >/dev/null
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$album_review_id\",\"p_rating\":3.5,\"p_body\":\"An updated album diary entry.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":true}" \
  "$smoke_tmp/restored-album-review.json"
invalid_album_rating_status="$(rpc_status "$collaborator_token" set_my_album_subject_state \
  "{\"p_canonical_album_id\":\"$album_canonical_id\",\"p_has_listened\":true,\"p_default_rating\":4.2,\"p_is_loved\":false,\"p_want_to_listen\":false}" \
  "$smoke_tmp/invalid-album-rating.json")"
[[ "$invalid_album_rating_status" == "400" ]]
rpc "$collaborator_token" set_my_album_subject_state \
  "{\"p_canonical_album_id\":\"$album_canonical_id\",\"p_has_listened\":true,\"p_default_rating\":4.0,\"p_is_loved\":true,\"p_want_to_listen\":true}" \
  "$smoke_tmp/rated-album-state.json"
jq -e '(if type == "array" then .[0] else . end) | .has_listened == true and .default_rating == 4.0 and .is_loved == true and .want_to_listen == false' "$smoke_tmp/rated-album-state.json" >/dev/null
rpc "$collaborator_token" set_my_album_subject_state \
  "{\"p_canonical_album_id\":\"$canonical_only_album_id\",\"p_has_listened\":false,\"p_default_rating\":2.5,\"p_is_loved\":false,\"p_want_to_listen\":true}" \
  "$smoke_tmp/second-rated-album-state.json"
jq -e '(if type == "array" then .[0] else . end) | .has_listened == true and .default_rating == 2.5 and .want_to_listen == false' "$smoke_tmp/second-rated-album-state.json" >/dev/null
rpc "$collaborator_token" set_my_album_subject_state \
  "{\"p_canonical_album_id\":\"$apple_title_only_album_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":false,\"p_want_to_listen\":true}" \
  "$smoke_tmp/want-album-state.json"
jq -e '(if type == "array" then .[0] else . end) | .has_listened == false and .default_rating == null and .want_to_listen == true' "$smoke_tmp/want-album-state.json" >/dev/null
rest_get "$conductor_token" \
  "profile_album_subject_states?select=profile_id&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/foreign-album-state.json"
[[ "$(jq 'length' "$smoke_tmp/foreign-album-state.json")" -eq 0 ]]
direct_album_state_write_status="$(rest_patch_status "$collaborator_token" \
  "profile_album_subject_states?profile_id=eq.$collaborator_id&canonical_album_id=eq.$album_canonical_id" \
  '{"default_rating":1.0}' \
  "$smoke_tmp/direct-album-state-write.json")"
[[ "$direct_album_state_write_status" == "403" ]]
rest_get "$collaborator_token" \
  "profile_album_subject_states?select=canonical_album_id,default_rating,canonical_albums(id,title,artist,artwork_url)&canonical_album_id=eq.$album_canonical_id" \
  "$smoke_tmp/swift-shaped-album-state.json"
jq -e --arg album "$album_canonical_id" 'length == 1 and .[0].canonical_album_id == $album and .[0].default_rating == 4.0 and .[0].canonical_albums.id == $album and .[0].canonical_albums.title == "Harmony Smoke Album"' "$smoke_tmp/swift-shaped-album-state.json" >/dev/null
# State changes do not rewrite the review's authored rating or Loved snapshot.
rest_get "$collaborator_token" \
  "music_reviews?select=id,rating,is_loved&id=eq.$album_review_id" \
  "$smoke_tmp/album-state-independent-review.json"
jq -e 'length == 1 and .[0].rating == 3.5 and .[0].is_loved == true' "$smoke_tmp/album-state-independent-review.json" >/dev/null

stage="owner album Ratings shelf keyset pagination"
rpc "$collaborator_token" list_my_album_subject_states \
  '{"p_before_updated_at":null,"p_before_canonical_album_id":null,"p_limit":1,"p_scope":"rated"}' \
  "$smoke_tmp/rated-album-first-page.json"
rated_album_first_id="$(jq -er '.[0].canonical_album_id' "$smoke_tmp/rated-album-first-page.json")"
rated_album_first_updated_at="$(jq -er '.[0].updated_at' "$smoke_tmp/rated-album-first-page.json")"
rest_get "$collaborator_token" \
  "rpc/list_my_album_subject_states?p_limit=1&p_scope=rated&select=canonical_album_id,default_rating,canonical_albums(id,title,provider_albums(provider,provider_album_id,storefront))" \
  "$smoke_tmp/rated-album-client-shape.json"
jq -e --arg album "$rated_album_first_id" 'length == 1 and .[0].canonical_album_id == $album and .[0].default_rating != null and .[0].canonical_albums.id == $album and (.[] | .canonical_albums.provider_albums | length) > 0' "$smoke_tmp/rated-album-client-shape.json" >/dev/null
rpc "$collaborator_token" list_my_album_subject_states \
  "{\"p_before_updated_at\":\"$rated_album_first_updated_at\",\"p_before_canonical_album_id\":\"$rated_album_first_id\",\"p_limit\":10,\"p_scope\":\"rated\"}" \
  "$smoke_tmp/rated-album-second-page.json"
jq -e --arg first "$rated_album_first_id" 'length == 1 and .[0].canonical_album_id != $first and .[0].default_rating != null' "$smoke_tmp/rated-album-second-page.json" >/dev/null
rpc "$collaborator_token" list_my_album_subject_states \
  '{"p_before_updated_at":null,"p_before_canonical_album_id":null,"p_limit":50,"p_scope":"want_to_listen"}' \
  "$smoke_tmp/want-album-page.json"
jq -e --arg album "$apple_title_only_album_id" 'length == 1 and .[0].canonical_album_id == $album and .[0].want_to_listen == true' "$smoke_tmp/want-album-page.json" >/dev/null
rpc "$conductor_token" list_my_album_subject_states \
  '{"p_before_updated_at":null,"p_before_canonical_album_id":null,"p_limit":50,"p_scope":"all"}' \
  "$smoke_tmp/foreign-album-state-page.json"
[[ "$(jq 'length' "$smoke_tmp/foreign-album-state-page.json")" -eq 0 ]]
partial_album_state_cursor_status="$(rpc_status "$collaborator_token" list_my_album_subject_states \
  "{\"p_before_updated_at\":\"$rated_album_first_updated_at\",\"p_before_canonical_album_id\":null,\"p_limit\":50,\"p_scope\":\"rated\"}" \
  "$smoke_tmp/partial-album-state-cursor.json")"
[[ "$partial_album_state_cursor_status" == "400" ]]
invalid_album_state_scope_status="$(rpc_status "$collaborator_token" list_my_album_subject_states \
  '{"p_before_updated_at":null,"p_before_canonical_album_id":null,"p_limit":50,"p_scope":"reviews"}' \
  "$smoke_tmp/invalid-album-state-scope.json")"
[[ "$invalid_album_state_scope_status" == "400" ]]

stage="canonical album visible-review aggregates"
rpc "$collaborator_token" get_my_active_music_review \
  "{\"p_subject_kind\":\"album\",\"p_canonical_track_id\":null,\"p_canonical_album_id\":\"$album_canonical_id\"}" \
  "$smoke_tmp/my-active-album-review.json"
jq -e --arg review "$album_review_id" 'length == 1 and .[0].id == $review' "$smoke_tmp/my-active-album-review.json" >/dev/null
duplicate_album_review_status="$(rpc_status "$collaborator_token" create_music_review \
  "{\"p_subject_kind\":\"album\",\"p_canonical_album_id\":\"$album_canonical_id\",\"p_rating\":2.0,\"p_body\":\"A newer album rating.\",\"p_visibility\":\"followers\",\"p_is_loved\":false}" \
  "$smoke_tmp/duplicate-album-review.json")"
[[ "$duplicate_album_review_status" == "409" ]]
jq -e '.details == "music_review_already_exists"' "$smoke_tmp/duplicate-album-review.json" >/dev/null
rpc "$conductor_token" get_canonical_album_state_aggregate \
  "{\"p_canonical_album_id\":\"$album_canonical_id\"}" \
  "$smoke_tmp/album-state-aggregate.json"
jq -e --arg album "$album_canonical_id" 'length == 1 and .[0].canonical_album_id == $album and .[0].rating_count == 1 and .[0].average_rating == 3.50 and .[0].listened_count == 1 and .[0].loved_count == 1 and .[0].want_to_listen_count == 0' "$smoke_tmp/album-state-aggregate.json" >/dev/null
rpc "$conductor_token" list_canonical_album_rating_distribution \
  "{\"p_canonical_album_id\":\"$album_canonical_id\"}" \
  "$smoke_tmp/album-rating-distribution.json"
jq -e 'length == 10 and (map(.rating_count) | add) == 1 and any(.[]; .rating == 3.5 and .rating_count == 1) and all(.[]; .rating == 3.5 or .rating_count == 0)' "$smoke_tmp/album-rating-distribution.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_album_subject_states?select=has_listened,default_rating,is_loved,want_to_listen&canonical_album_id=eq.$album_canonical_id" \
  "$smoke_tmp/state-after-newer-album-review-delete.json"
jq -e 'length == 1 and .[0].has_listened == true and .[0].default_rating == 4.0 and .[0].is_loved == true and .[0].want_to_listen == false' "$smoke_tmp/state-after-newer-album-review-delete.json" >/dev/null
rpc "$conductor_token" get_canonical_album_state_aggregate \
  "{\"p_canonical_album_id\":\"$album_canonical_id\"}" \
  "$smoke_tmp/album-state-aggregate-after-newest-delete.json"
jq -e 'length == 1 and .[0].rating_count == 1 and .[0].average_rating == 3.50 and .[0].loved_count == 1' "$smoke_tmp/album-state-aggregate-after-newest-delete.json" >/dev/null

stage="album state empty-row normalization"
rpc "$collaborator_token" set_my_album_subject_state \
  "{\"p_canonical_album_id\":\"$canonical_only_album_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":false,\"p_want_to_listen\":false}" \
  "$smoke_tmp/cleared-album-state.json"
jq -e '(if type == "array" then .[0] else . end) | .has_listened == false and .default_rating == null and .is_loved == false and .want_to_listen == false' "$smoke_tmp/cleared-album-state.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_album_subject_states?select=canonical_album_id&canonical_album_id=eq.$canonical_only_album_id" \
  "$smoke_tmp/removed-empty-album-state.json"
[[ "$(jq 'length' "$smoke_tmp/removed-empty-album-state.json")" -eq 0 ]]

album_diary_link_status="$(rpc_status "$collaborator_token" update_listening_diary_entry_with_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"followers\",\"p_is_relisten\":true,\"p_tags\":[\"atomic\",\"night\"],\"p_review_id\":\"$album_review_id\",\"p_rating\":2.5}" \
  "$smoke_tmp/album-diary-link.json")"
[[ "$album_diary_link_status" == "400" ]]

stage="visible profile shelves keyset and privacy"
rpc "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":true,\"p_want_to_listen\":true}" \
  "$smoke_tmp/loved-want-to-listen-state.json"
rpc "$conductor_token" list_profile_loved_tracks \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_updated_at\":null,\"p_before_canonical_track_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/private-loved-shelf.json"
[[ "$(jq 'length' "$smoke_tmp/private-loved-shelf.json")" -eq 0 ]]
rpc "$collaborator_token" list_profile_loved_tracks \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_updated_at\":null,\"p_before_canonical_track_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/owner-loved-shelf.json"
jq -e 'length == 2 and all(.[]; (keys | sort) == ["canonical_track","canonical_track_id","profile_id","updated_at"]) and all(.[]; (.canonical_track | keys | sort) == ["album","artist","artwork_url","duration_ms","id","is_explicit","title"])' "$smoke_tmp/owner-loved-shelf.json" >/dev/null
rest_patch "$collaborator_token" \
  "profile_social_settings?profile_id=eq.$collaborator_id" \
  '{"live_visibility":"followers","shelf_visibility":"followers"}' \
  "$smoke_tmp/follower-visible-shelf-setting.json"
jq -e 'length == 1 and .[0].live_visibility == "followers" and .[0].shelf_visibility == "followers"' "$smoke_tmp/follower-visible-shelf-setting.json" >/dev/null
rpc "$conductor_token" list_profile_loved_tracks \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_updated_at\":null,\"p_before_canonical_track_id\":null,\"p_limit\":1}" \
  "$smoke_tmp/loved-shelf-first-page.json"
loved_first_track_id="$(jq -er '.[0].canonical_track_id' "$smoke_tmp/loved-shelf-first-page.json")"
loved_first_updated_at="$(jq -er '.[0].updated_at' "$smoke_tmp/loved-shelf-first-page.json")"
rpc "$conductor_token" list_profile_loved_tracks \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_updated_at\":\"$loved_first_updated_at\",\"p_before_canonical_track_id\":\"$loved_first_track_id\",\"p_limit\":10}" \
  "$smoke_tmp/loved-shelf-second-page.json"
jq -e --arg first "$loved_first_track_id" 'length == 1 and .[0].canonical_track_id != $first' "$smoke_tmp/loved-shelf-second-page.json" >/dev/null
rpc "$collaborator_token" create_music_review \
  "{\"p_subject_kind\":\"track\",\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_rating\":3.0,\"p_body\":\"Private blocker review.\",\"p_visibility\":\"private\",\"p_is_loved\":false}" \
  "$smoke_tmp/private-blocker-review.json"
private_blocker_review_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/private-blocker-review.json")"
clear_listened_with_review_status="$(rpc_status "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":false,\"p_want_to_listen\":false}" \
  "$smoke_tmp/clear-listened-with-review.json")"
[[ "$clear_listened_with_review_status" == "400" ]]
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=has_listened,default_rating,is_loved,want_to_listen&canonical_track_id=eq.$spotify_url_track_id" \
  "$smoke_tmp/rejected-clear-preserved-state.json"
jq -e 'length == 1 and .[0].has_listened == true and .[0].default_rating == 3.0 and .[0].is_loved == false and .[0].want_to_listen == false' "$smoke_tmp/rejected-clear-preserved-state.json" >/dev/null
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$private_blocker_review_id\"}" \
  "$smoke_tmp/deleted-private-blocker-review.json"
rpc "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":false,\"p_want_to_listen\":false}" \
  "$smoke_tmp/empty-track-subject-state.json"
jq -e '(if type == "array" then .[0] else . end) | .has_listened == false and .default_rating == null and .is_loved == false and .want_to_listen == false' "$smoke_tmp/empty-track-subject-state.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=canonical_track_id&canonical_track_id=eq.$spotify_url_track_id" \
  "$smoke_tmp/removed-empty-track-subject-state.json"
[[ "$(jq 'length' "$smoke_tmp/removed-empty-track-subject-state.json")" -eq 0 ]]
rpc "$conductor_token" list_profile_listening_diary \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_played_at\":null,\"p_before_id\":null,\"p_limit\":1}" \
  "$smoke_tmp/profile-diary-first-page.json"
profile_diary_first_id="$(jq -er '.[0].id' "$smoke_tmp/profile-diary-first-page.json")"
profile_diary_first_played_at="$(jq -er '.[0].played_at' "$smoke_tmp/profile-diary-first-page.json")"
rpc "$conductor_token" list_profile_listening_diary \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_played_at\":\"$profile_diary_first_played_at\",\"p_before_id\":\"$profile_diary_first_id\",\"p_limit\":10}" \
  "$smoke_tmp/profile-diary-second-page.json"
jq -e --arg first "$profile_diary_first_id" 'length == 1 and .[0].id != $first and .[0].source == "manual"' "$smoke_tmp/profile-diary-second-page.json" >/dev/null
rpc "$conductor_token" list_profile_music_reviews \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":1}" \
  "$smoke_tmp/profile-review-first-page.json"
profile_review_first_id="$(jq -er '.[0].id' "$smoke_tmp/profile-review-first-page.json")"
profile_review_first_created_at="$(jq -er '.[0].created_at' "$smoke_tmp/profile-review-first-page.json")"
[[ "$profile_review_first_id" == "$album_review_id" ]]
rpc "$conductor_token" list_profile_music_reviews \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_created_at\":\"$profile_review_first_created_at\",\"p_before_id\":\"$profile_review_first_id\",\"p_limit\":10}" \
  "$smoke_tmp/profile-review-second-page.json"
jq -e --arg review "$review_id" 'length == 1 and .[0].id == $review' "$smoke_tmp/profile-review-second-page.json" >/dev/null

stage="owner review library pagination and exhaustive stats"
rpc "$collaborator_token" list_my_music_reviews \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":1}' \
  "$smoke_tmp/owner-review-first-page.json"
owner_review_first_id="$(jq -er '.[0].id' "$smoke_tmp/owner-review-first-page.json")"
owner_review_first_created_at="$(jq -er '.[0].created_at' "$smoke_tmp/owner-review-first-page.json")"
[[ "$owner_review_first_id" == "$album_review_id" ]]
rpc "$collaborator_token" list_my_music_reviews \
  "{\"p_before_created_at\":\"$owner_review_first_created_at\",\"p_before_id\":\"$owner_review_first_id\",\"p_limit\":10}" \
  "$smoke_tmp/owner-review-second-page.json"
jq -e --arg first "$owner_review_first_id" --arg review "$review_id" 'length == 1 and .[0].id == $review and .[0].id != $first' "$smoke_tmp/owner-review-second-page.json" >/dev/null
rpc "$conductor_token" list_my_music_reviews \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":50}' \
  "$smoke_tmp/foreign-owner-review-page.json"
[[ "$(jq 'length' "$smoke_tmp/foreign-owner-review-page.json")" -eq 0 ]]
partial_owner_review_cursor_status="$(rpc_status "$collaborator_token" list_my_music_reviews \
  "{\"p_before_created_at\":\"$owner_review_first_created_at\",\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/partial-owner-review-cursor.json")"
[[ "$partial_owner_review_cursor_status" == "400" ]]
oversized_owner_review_page_status="$(rpc_status "$collaborator_token" list_my_music_reviews \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":101}' \
  "$smoke_tmp/oversized-owner-review-page.json")"
[[ "$oversized_owner_review_page_status" == "400" ]]
rpc "$collaborator_token" get_my_music_review_stats '{}' "$smoke_tmp/owner-review-stats.json"
jq -e 'length == 1 and .[0].review_count == 2 and .[0].song_count == 1 and .[0].album_count == 1 and .[0].loved_count == 2 and .[0].average_rating == 4.0' "$smoke_tmp/owner-review-stats.json" >/dev/null
rpc "$conductor_token" get_my_music_review_stats '{}' "$smoke_tmp/empty-owner-review-stats.json"
jq -e 'length == 1 and .[0].review_count == 0 and .[0].song_count == 0 and .[0].album_count == 0 and .[0].loved_count == 0 and .[0].average_rating == null' "$smoke_tmp/empty-owner-review-stats.json" >/dev/null

stage="exhaustive owner rating distribution"
rpc "$collaborator_token" get_my_rating_distribution \
  '{"p_subject_kind":"all"}' \
  "$smoke_tmp/all-rating-distribution.json"
rpc "$collaborator_token" get_my_rating_distribution \
  '{"p_subject_kind":"track"}' \
  "$smoke_tmp/track-rating-distribution.json"
rpc "$collaborator_token" get_my_rating_distribution \
  '{"p_subject_kind":"album"}' \
  "$smoke_tmp/album-owner-rating-distribution.json"
jq -e '. as $rows |
  length == 10
  and map(.rating) == [0.5,1,1.5,2,2.5,3,3.5,4,4.5,5]
  and all($rows[]; .scope == "all" and .total_ratings == $rows[0].total_ratings and .average_rating == $rows[0].average_rating)
  and (map(.rating_count) | add) == $rows[0].total_ratings
' "$smoke_tmp/all-rating-distribution.json" >/dev/null
jq -e '. as $rows |
  length == 10
  and all($rows[]; .scope == "track" and .total_ratings == $rows[0].total_ratings)
  and (map(.rating_count) | add) == $rows[0].total_ratings
' "$smoke_tmp/track-rating-distribution.json" >/dev/null
jq -e '. as $rows |
  length == 10
  and all($rows[]; .scope == "album" and .total_ratings == $rows[0].total_ratings)
  and (map(.rating_count) | add) == $rows[0].total_ratings
' "$smoke_tmp/album-owner-rating-distribution.json" >/dev/null
jq -e --slurpfile tracks "$smoke_tmp/track-rating-distribution.json" \
  --slurpfile albums "$smoke_tmp/album-owner-rating-distribution.json" '
  .[0].total_ratings == ($tracks[0][0].total_ratings + $albums[0][0].total_ratings)
' "$smoke_tmp/all-rating-distribution.json" >/dev/null
# Compare every combined bucket with its two independently scoped buckets.
jq -e -n --slurpfile all "$smoke_tmp/all-rating-distribution.json" \
  --slurpfile tracks "$smoke_tmp/track-rating-distribution.json" \
  --slurpfile albums "$smoke_tmp/album-owner-rating-distribution.json" '
  [range(0; 10) as $index |
    $all[0][$index].rating_count
      == ($tracks[0][$index].rating_count + $albums[0][$index].rating_count)]
  | all
' >/dev/null
rpc "$conductor_token" get_my_rating_distribution '{}' \
  "$smoke_tmp/empty-owner-rating-distribution.json"
jq -e '
  length == 10
  and all(.[]; .scope == "all" and .rating_count == 0 and .total_ratings == 0 and .average_rating == null)
' "$smoke_tmp/empty-owner-rating-distribution.json" >/dev/null
invalid_owner_rating_scope_status="$(rpc_status "$collaborator_token" get_my_rating_distribution \
  '{"p_subject_kind":"playlist"}' \
  "$smoke_tmp/invalid-owner-rating-scope.json")"
[[ "$invalid_owner_rating_scope_status" == "400" ]]

stage="following written reviews keyset, scope, and privacy"
rpc "$conductor_token" list_following_reviews \
  '{"p_subject_kind":"all","p_before_created_at":null,"p_before_id":null,"p_limit":1}' \
  "$smoke_tmp/following-review-first-page.json"
following_review_first_id="$(jq -er '.[0].id' "$smoke_tmp/following-review-first-page.json")"
following_review_first_created_at="$(jq -er '.[0].created_at' "$smoke_tmp/following-review-first-page.json")"
[[ "$following_review_first_id" == "$album_review_id" ]]
rpc "$conductor_token" list_following_reviews \
  "{\"p_subject_kind\":\"all\",\"p_before_created_at\":\"$following_review_first_created_at\",\"p_before_id\":\"$following_review_first_id\",\"p_limit\":1}" \
  "$smoke_tmp/following-review-second-page.json"
jq -e --arg first "$following_review_first_id" --arg review "$review_id" \
  'length == 1 and .[0].id == $review and .[0].id != $first' \
  "$smoke_tmp/following-review-second-page.json" >/dev/null
# The subject predicate is applied before LIMIT: the older track remains the
# first track page even though the newer album is the first combined page.
rpc "$conductor_token" list_following_reviews \
  '{"p_subject_kind":"TRACK","p_before_created_at":null,"p_before_id":null,"p_limit":1}' \
  "$smoke_tmp/following-track-review-page.json"
jq -e --arg review "$review_id" \
  'length == 1 and .[0].id == $review and .[0].subject_kind == "track"' \
  "$smoke_tmp/following-track-review-page.json" >/dev/null
rest_get "$conductor_token" \
  'rpc/list_following_reviews?p_subject_kind=album&p_limit=1&select=id,subject_kind,subject_title,profiles!music_reviews_profile_id_fkey(display_name),canonical_albums(title,artist,artwork_url)' \
  "$smoke_tmp/following-review-client-shape.json"
jq -e --arg review "$album_review_id" '
  length == 1 and .[0].id == $review and .[0].subject_kind == "album"
  and .[0].profiles.display_name != null and .[0].canonical_albums.title == "Harmony Smoke Album"
' "$smoke_tmp/following-review-client-shape.json" >/dev/null

# A requested edge is not an accepted outgoing follow.
rpc "$directory_token" request_social_follow \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/requested-review-follow.json"
rpc "$directory_token" list_following_reviews \
  '{"p_subject_kind":"all","p_before_created_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/requested-following-review-page.json"
[[ "$(jq 'length' "$smoke_tmp/requested-following-review-page.json")" -eq 0 ]]

# Rating-only state is legitimate owner data but never becomes a blank social
# post or an authored review row.
rest_get "$collaborator_token" \
  "music_reviews?select=id&profile_id=eq.$collaborator_id&canonical_track_id=eq.$spotify_url_track_id&deleted_at=is.null" \
  "$smoke_tmp/rating-only-following-before.json"
rpc "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_has_listened\":true,\"p_default_rating\":3.0,\"p_is_loved\":false,\"p_want_to_listen\":false}" \
  "$smoke_tmp/rating-only-following-state.json"
rest_get "$collaborator_token" \
  "music_reviews?select=id&profile_id=eq.$collaborator_id&canonical_track_id=eq.$spotify_url_track_id&deleted_at=is.null" \
  "$smoke_tmp/rating-only-following-after.json"
[[ "$(jq 'length' "$smoke_tmp/rating-only-following-after.json")" -eq "$(jq 'length' "$smoke_tmp/rating-only-following-before.json")" ]]
rpc "$conductor_token" list_following_reviews \
  '{"p_subject_kind":"track","p_before_created_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/following-review-rating-only-excluded.json"
jq -e --arg written "$review_id" '
  any(.[]; .id == $written) and all(.[]; (.body | gsub("^[[:space:]]+|[[:space:]]+$"; "") | length) > 0)
' "$smoke_tmp/following-review-rating-only-excluded.json" >/dev/null
rpc "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":true,\"p_want_to_listen\":true}" \
  "$smoke_tmp/rating-only-following-state-restore.json"

# Current visibility is authoritative; a private review never leaks through
# the accepted follow edge or the subject-specific page.
rpc "$collaborator_token" create_music_review \
  "{\"p_subject_kind\":\"track\",\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_rating\":3.0,\"p_body\":\"A private written review.\",\"p_visibility\":\"private\"}" \
  "$smoke_tmp/private-following-review.json"
private_following_review_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/private-following-review.json")"
rpc "$conductor_token" list_following_reviews \
  '{"p_subject_kind":"track","p_before_created_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/private-following-review-page.json"
jq -e --arg private_review "$private_following_review_id" --arg written "$review_id" '
  all(.[]; .id != $private_review) and any(.[]; .id == $written)
' "$smoke_tmp/private-following-review-page.json" >/dev/null
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$private_following_review_id\"}" \
  "$smoke_tmp/private-following-review-delete.json"
rpc "$collaborator_token" set_my_track_subject_state \
  "{\"p_canonical_track_id\":\"$spotify_url_track_id\",\"p_has_listened\":false,\"p_default_rating\":null,\"p_is_loved\":true,\"p_want_to_listen\":true}" \
  "$smoke_tmp/private-following-state-restore.json"

partial_following_review_cursor_status="$(rpc_status "$conductor_token" list_following_reviews \
  "{\"p_subject_kind\":\"all\",\"p_before_created_at\":\"$following_review_first_created_at\",\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/partial-following-review-cursor.json")"
[[ "$partial_following_review_cursor_status" == "400" ]]
invalid_following_review_scope_status="$(rpc_status "$conductor_token" list_following_reviews \
  '{"p_subject_kind":"playlist","p_before_created_at":null,"p_before_id":null,"p_limit":50}' \
  "$smoke_tmp/invalid-following-review-scope.json")"
[[ "$invalid_following_review_scope_status" == "400" ]]
zero_following_review_limit_status="$(rpc_status "$conductor_token" list_following_reviews \
  '{"p_subject_kind":"all","p_before_created_at":null,"p_before_id":null,"p_limit":0}' \
  "$smoke_tmp/zero-following-review-limit.json")"
[[ "$zero_following_review_limit_status" == "400" ]]
oversized_following_review_limit_status="$(rpc_status "$conductor_token" list_following_reviews \
  '{"p_subject_kind":"all","p_before_created_at":null,"p_before_id":null,"p_limit":101}' \
  "$smoke_tmp/oversized-following-review-limit.json")"
[[ "$oversized_following_review_limit_status" == "400" ]]

rest_get "$collaborator_token" \
  "music_reviews?select=updated_at,heart_count,comment_count&id=eq.$review_id" \
  "$smoke_tmp/review-engagement-counters-before.json"
review_updated_at_before_engagement="$(jq -er '.[0].updated_at' "$smoke_tmp/review-engagement-counters-before.json")"
jq -e 'length == 1 and .[0].heart_count == 0 and .[0].comment_count == 0' \
  "$smoke_tmp/review-engagement-counters-before.json" >/dev/null
rpc "$conductor_token" add_review_comment \
  "{\"p_review_id\":\"$review_id\",\"p_body\":\"Agreed.\"}" \
  "$smoke_tmp/review-comment.json"
comment_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/review-comment.json")"
rpc "$collaborator_token" add_review_comment \
  "{\"p_review_id\":\"$review_id\",\"p_body\":\"Author context for the second page.\"}" \
  "$smoke_tmp/review-owner-comment.json"
owner_comment_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/review-owner-comment.json")"
rpc "$conductor_token" toggle_review_reaction \
  "{\"p_review_id\":\"$review_id\",\"p_kind\":\"heart\"}" \
  "$smoke_tmp/review-reaction.json"
[[ "$(jq -er '.' "$smoke_tmp/review-reaction.json")" == "true" ]]
stage="paginated review engagement"
rest_get "$collaborator_token" \
  "music_reviews?select=updated_at,heart_count,comment_count&id=eq.$review_id" \
  "$smoke_tmp/review-engagement-counters-added.json"
jq -e --arg updated_at "$review_updated_at_before_engagement" \
  'length == 1 and .[0].heart_count == 1 and .[0].comment_count == 2 and .[0].updated_at == $updated_at' \
  "$smoke_tmp/review-engagement-counters-added.json" >/dev/null
rpc "$conductor_token" list_review_comments \
  "{\"p_review_id\":\"$review_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":1}" \
  "$smoke_tmp/review-comments-first-page.json"
review_comment_first_id="$(jq -er '.[0].id' "$smoke_tmp/review-comments-first-page.json")"
review_comment_first_created_at="$(jq -er '.[0].created_at' "$smoke_tmp/review-comments-first-page.json")"
[[ "$review_comment_first_id" == "$owner_comment_id" ]]
rpc "$conductor_token" list_review_comments \
  "{\"p_review_id\":\"$review_id\",\"p_before_created_at\":\"$review_comment_first_created_at\",\"p_before_id\":\"$review_comment_first_id\",\"p_limit\":1}" \
  "$smoke_tmp/review-comments-second-page.json"
jq -e --arg first "$review_comment_first_id" --arg older "$comment_id" \
  'length == 1 and .[0].id == $older and .[0].id != $first' \
  "$smoke_tmp/review-comments-second-page.json" >/dev/null
partial_review_comment_cursor_status="$(rpc_status "$conductor_token" list_review_comments \
  "{\"p_review_id\":\"$review_id\",\"p_before_created_at\":\"$review_comment_first_created_at\",\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/partial-review-comment-cursor.json")"
[[ "$partial_review_comment_cursor_status" == "400" ]]
oversized_review_comment_page_status="$(rpc_status "$conductor_token" list_review_comments \
  "{\"p_review_id\":\"$review_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":101}" \
  "$smoke_tmp/oversized-review-comment-page.json")"
[[ "$oversized_review_comment_page_status" == "400" ]]
rpc "$conductor_token" get_review_engagement \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/review-engagement-hearted-viewer.json"
jq -e '.heart_count == 1 and .comment_count == 2 and .viewer_has_hearted == true' \
  "$smoke_tmp/review-engagement-hearted-viewer.json" >/dev/null
rpc "$collaborator_token" get_review_engagement \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/review-engagement-owner-viewer.json"
jq -e '.heart_count == 1 and .comment_count == 2 and .viewer_has_hearted == false' \
  "$smoke_tmp/review-engagement-owner-viewer.json" >/dev/null
rest_get "$collaborator_token" \
  "social_notifications?select=kind,actor_id,review_id&actor_id=eq.$conductor_id&review_id=eq.$review_id&order=created_at.asc" \
  "$smoke_tmp/review-notifications.json"
jq -e 'length == 2 and ([.[].kind] | sort) == ["review_comment","review_reaction"]' "$smoke_tmp/review-notifications.json" >/dev/null
rest_get "$conductor_token" \
  "music_reviews?select=id,review_comments(id,author_id,body,created_at,profiles(display_name)),review_reactions(profile_id,kind)&id=eq.$review_id" \
  "$smoke_tmp/review-social-detail.json"
jq -e 'length == 1 and (.[] | .review_comments | length) == 2 and (.[] | .review_reactions | length) == 1' "$smoke_tmp/review-social-detail.json" >/dev/null
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":4.5,\"p_body\":\"A great Harmony smoke review.\",\"p_visibility\":\"private\",\"p_contains_spoilers\":true,\"p_is_loved\":true}" \
  "$smoke_tmp/private-review-for-engagement-authorization.json"
rest_get "$conductor_token" \
  "music_reviews?select=id,profile_id&id=eq.$review_id&limit=1" \
  "$smoke_tmp/private-notification-review-target.json"
[[ "$(jq 'length' "$smoke_tmp/private-notification-review-target.json")" -eq 0 ]]
hidden_review_comments_status="$(rpc_status "$conductor_token" list_review_comments \
  "{\"p_review_id\":\"$review_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/hidden-review-comments.json")"
[[ "$hidden_review_comments_status" == "400" || "$hidden_review_comments_status" == "403" || "$hidden_review_comments_status" == "404" ]]
hidden_review_engagement_status="$(rpc_status "$conductor_token" get_review_engagement \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/hidden-review-engagement.json")"
[[ "$hidden_review_engagement_status" == "400" || "$hidden_review_engagement_status" == "403" || "$hidden_review_engagement_status" == "404" ]]
rpc "$collaborator_token" get_review_engagement \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/private-review-owner-engagement.json"
jq -e '.heart_count == 1 and .comment_count == 2 and .viewer_has_hearted == false' \
  "$smoke_tmp/private-review-owner-engagement.json" >/dev/null
unauthorized_review_update_status="$(rpc_status "$conductor_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":1.0,\"p_body\":\"Not mine\",\"p_visibility\":\"private\",\"p_contains_spoilers\":false}" \
  "$smoke_tmp/unauthorized-review-update.json")"
[[ "$unauthorized_review_update_status" == "400" || "$unauthorized_review_update_status" == "404" ]]
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":5.0,\"p_body\":\"Updated Harmony smoke review.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":false}" \
  "$smoke_tmp/review-update.json"
rest_get "$conductor_token" \
  "music_reviews?select=id,rating,contains_spoilers,is_loved,body&id=eq.$review_id" \
  "$smoke_tmp/updated-review.json"
jq -e 'length == 1 and .[0].rating == 5.0 and .[0].contains_spoilers == false and .[0].is_loved == false and .[0].body == "Updated Harmony smoke review."' "$smoke_tmp/updated-review.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=default_rating,is_loved&canonical_track_id=eq.$canonical_track_id" \
  "$smoke_tmp/review-synchronized-track-state.json"
jq -e 'length == 1 and .[0].default_rating == 5.0 and .[0].is_loved == false' "$smoke_tmp/review-synchronized-track-state.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_history_entries?select=rating&id=eq.$history_entry_id" \
  "$smoke_tmp/review-independent-diary-rating.json"
jq -e 'length == 1 and .[0].rating == 2.5' "$smoke_tmp/review-independent-diary-rating.json" >/dev/null

stage="optional review ratings"
rpc "$collaborator_token" create_music_review \
  "{\"p_subject_kind\":\"track\",\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_body\":\"Created without assigning stars.\",\"p_visibility\":\"private\"}" \
  "$smoke_tmp/created-unrated-review.json"
created_unrated_review_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/created-unrated-review.json")"
rest_get "$collaborator_token" \
  "music_reviews?select=id,rating,body&id=eq.$created_unrated_review_id" \
  "$smoke_tmp/created-unrated-review-row.json"
jq -e 'length == 1 and .[0].rating == null and .[0].body == "Created without assigning stars."' \
  "$smoke_tmp/created-unrated-review-row.json" >/dev/null
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$created_unrated_review_id\"}" \
  "$smoke_tmp/created-unrated-review-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/created-unrated-review-delete.json")" == "true" ]]
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_body\":\"Written insight without a star rating.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":false}" \
  "$smoke_tmp/unrated-review-update.json"
rest_get "$collaborator_token" \
  "music_reviews?select=id,rating,body&id=eq.$review_id" \
  "$smoke_tmp/unrated-review.json"
jq -e 'length == 1 and .[0].rating == null and .[0].body == "Written insight without a star rating."' \
  "$smoke_tmp/unrated-review.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=default_rating,is_loved,has_listened&canonical_track_id=eq.$canonical_track_id" \
  "$smoke_tmp/unrated-review-subject-state.json"
jq -e 'length == 1 and .[0].default_rating == null and .[0].is_loved == false and .[0].has_listened == true' \
  "$smoke_tmp/unrated-review-subject-state.json" >/dev/null
rpc "$collaborator_token" get_my_music_review_stats '{}' \
  "$smoke_tmp/optional-rating-owner-stats.json"
jq -e 'length == 1 and .[0].review_count == 2 and .[0].average_rating == 3.5' \
  "$smoke_tmp/optional-rating-owner-stats.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_history_entries?select=rating&id=eq.$history_entry_id" \
  "$smoke_tmp/unrated-review-independent-diary.json"
jq -e 'length == 1 and .[0].rating == 2.5' "$smoke_tmp/unrated-review-independent-diary.json" >/dev/null
empty_rated_update_status="$(rpc_status "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":4.0,\"p_body\":\"   \",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":false}" \
  "$smoke_tmp/empty-rated-review-update.json")"
[[ "$empty_rated_update_status" == "400" ]]
jq -e '.details == "review_body_required"' "$smoke_tmp/empty-rated-review-update.json" >/dev/null
invalid_optional_rating_status="$(rpc_status "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":4.2,\"p_body\":\"Invalid rating.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":false}" \
  "$smoke_tmp/invalid-optional-review-rating.json")"
[[ "$invalid_optional_rating_status" == "400" ]]
# Restore the long-lived fixture for the remaining reaction and delete checks.
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":5.0,\"p_body\":\"Updated Harmony smoke review.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":false}" \
  "$smoke_tmp/restored-rated-review.json"
# The review owner may moderate another member's comment.
rpc "$collaborator_token" delete_review_comment \
  "{\"p_comment_id\":\"$comment_id\"}" \
  "$smoke_tmp/comment-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/comment-delete.json")" == "true" ]]
rest_get "$conductor_token" \
  "review_comments?select=id&id=eq.$comment_id" \
  "$smoke_tmp/deleted-comment.json"
[[ "$(jq 'length' "$smoke_tmp/deleted-comment.json")" -eq 0 ]]
rest_get "$collaborator_token" \
  "music_reviews?select=heart_count,comment_count&id=eq.$review_id" \
  "$smoke_tmp/review-engagement-counters-comment-deleted.json"
jq -e 'length == 1 and .[0].heart_count == 1 and .[0].comment_count == 1' \
  "$smoke_tmp/review-engagement-counters-comment-deleted.json" >/dev/null
rpc "$conductor_token" list_review_comments \
  "{\"p_review_id\":\"$review_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/review-comments-after-soft-delete.json"
jq -e --arg remaining "$owner_comment_id" \
  'length == 1 and .[0].id == $remaining' \
  "$smoke_tmp/review-comments-after-soft-delete.json" >/dev/null
rpc "$conductor_token" get_review_engagement \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/review-engagement-after-soft-delete.json"
jq -e '.heart_count == 1 and .comment_count == 1 and .viewer_has_hearted == true' \
  "$smoke_tmp/review-engagement-after-soft-delete.json" >/dev/null
rpc "$conductor_token" toggle_review_reaction \
  "{\"p_review_id\":\"$review_id\",\"p_kind\":\"heart\"}" \
  "$smoke_tmp/review-heart-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/review-heart-delete.json")" == "false" ]]
rest_get "$collaborator_token" \
  "music_reviews?select=heart_count,comment_count&id=eq.$review_id" \
  "$smoke_tmp/review-engagement-counters-heart-deleted.json"
jq -e 'length == 1 and .[0].heart_count == 0 and .[0].comment_count == 1' \
  "$smoke_tmp/review-engagement-counters-heart-deleted.json" >/dev/null
rpc "$conductor_token" get_review_engagement \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/review-engagement-after-heart-delete.json"
jq -e '.heart_count == 0 and .comment_count == 1 and .viewer_has_hearted == false' \
  "$smoke_tmp/review-engagement-after-heart-delete.json" >/dev/null
repeat_comment_delete_status="$(rpc_status "$collaborator_token" delete_review_comment \
  "{\"p_comment_id\":\"$comment_id\"}" \
  "$smoke_tmp/repeat-comment-delete.json")"
[[ "$repeat_comment_delete_status" == "200" ]]
[[ "$(jq -er '.' "$smoke_tmp/repeat-comment-delete.json")" == "false" ]]
rpc "$conductor_token" add_review_comment \
  "{\"p_review_id\":\"$review_id\",\"p_body\":\"I can remove my own follow-up.\"}" \
  "$smoke_tmp/author-owned-review-comment.json"
author_owned_comment_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/author-owned-review-comment.json")"
direct_review_comment_write_status="$(rest_patch_status "$collaborator_token" \
  "review_comments?id=eq.$author_owned_comment_id" \
  '{"body":"Direct moderation must remain forbidden."}' \
  "$smoke_tmp/direct-review-comment-write.json")"
[[ "$direct_review_comment_write_status" == "403" ]]
rpc "$conductor_token" delete_review_comment \
  "{\"p_comment_id\":\"$author_owned_comment_id\"}" \
  "$smoke_tmp/author-comment-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/author-comment-delete.json")" == "true" ]]

stage="atomic private music lists"
rest_get "$collaborator_token" \
  "queue_items?select=id&session_id=eq.$session_id" \
  "$smoke_tmp/list-queue-before.json"
list_queue_before="$(jq 'length' "$smoke_tmp/list-queue-before.json")"
rest_get "$collaborator_token" \
  "listening_history_entries?select=id&canonical_track_id=eq.$spotify_url_track_id" \
  "$smoke_tmp/list-history-before.json"
list_history_before="$(jq 'length' "$smoke_tmp/list-history-before.json")"
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=canonical_track_id&canonical_track_id=eq.$spotify_url_track_id" \
  "$smoke_tmp/list-state-before.json"
list_state_before="$(jq 'length' "$smoke_tmp/list-state-before.json")"

direct_list_insert_status="$(curl --silent --show-error \
  -X POST "$supabase_url/rest/v1/music_lists" \
  -H "apikey: $publishable_key" \
  -H "Authorization: Bearer $collaborator_token" \
  -H "Content-Type: application/json" \
  --data "{\"owner_id\":\"$collaborator_id\",\"title\":\"Bypass\"}" \
  -o "$smoke_tmp/direct-list-insert.json" \
  -w '%{http_code}')"
[[ "$direct_list_insert_status" == "401" || "$direct_list_insert_status" == "403" ]]

list_entries_json="$(jq -nc \
  --arg first "$spotify_url_track_id" \
  --arg second "$canonical_track_id" \
  '[
    {canonical_track_id:$first,note:"Opener"},
    {canonical_track_id:$second,note:"Closer"}
  ]')"
save_list_body="$(jq -nc \
  --arg title 'Harmony smoke sequence' \
  --arg description 'An atomic ordered list.' \
  --argjson tags '["party","night"]' \
  --argjson entries "$list_entries_json" \
  '{p_list_id:null,p_title:$title,p_description:$description,p_tags:$tags,p_is_ranked:true,p_visibility:"private",p_entries:$entries,p_expected_revision:null}')"
rpc "$collaborator_token" save_music_list "$save_list_body" "$smoke_tmp/music-list-create.json"
music_list_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/music-list-create.json")"
music_list_revision="$(jq -er 'if type == "array" then .[0].entries_revision else .entries_revision end' "$smoke_tmp/music-list-create.json")"

rest_get "$conductor_token" \
  "music_lists?select=id&id=eq.$music_list_id&limit=1" \
  "$smoke_tmp/private-list-follower.json"
[[ "$(jq 'length' "$smoke_tmp/private-list-follower.json")" -eq 0 ]]
private_entries_status="$(rpc_status "$conductor_token" list_music_list_entries \
  "{\"p_list_id\":\"$music_list_id\",\"p_after_position\":null,\"p_limit\":100}" \
  "$smoke_tmp/private-list-entries-follower.json")"
[[ "$private_entries_status" == "400" || "$private_entries_status" == "403" || "$private_entries_status" == "404" ]]
rpc "$collaborator_token" list_music_list_entries \
  "{\"p_list_id\":\"$music_list_id\",\"p_after_position\":null,\"p_limit\":100}" \
  "$smoke_tmp/private-list-entries-owner.json"
jq -e --arg first "$spotify_url_track_id" --arg second "$canonical_track_id" \
  'length == 2 and .[0].position == 1 and .[0].canonical_track_id == $first and .[1].position == 2 and .[1].canonical_track_id == $second' \
  "$smoke_tmp/private-list-entries-owner.json" >/dev/null

duplicate_draft_status="$(rpc_status "$collaborator_token" save_music_list \
  "$(jq -nc --arg track "$spotify_url_track_id" '{p_list_id:null,p_title:"Duplicate draft",p_description:"",p_tags:[],p_is_ranked:false,p_visibility:"private",p_entries:[{canonical_track_id:$track,note:""},{canonical_track_id:$track,note:"again"}],p_expected_revision:null}')" \
  "$smoke_tmp/duplicate-list-draft.json")"
[[ "$duplicate_draft_status" == "400" || "$duplicate_draft_status" == "404" ]]
rest_get "$collaborator_token" \
  "music_lists?select=id&owner_id=eq.$collaborator_id&deleted_at=is.null" \
  "$smoke_tmp/owner-lists-after-rejected-draft.json"
[[ "$(jq 'length' "$smoke_tmp/owner-lists-after-rejected-draft.json")" -eq 1 ]]

rest_get "$collaborator_token" \
  "queue_items?select=id&session_id=eq.$session_id" \
  "$smoke_tmp/list-queue-after.json"
[[ "$(jq 'length' "$smoke_tmp/list-queue-after.json")" -eq "$list_queue_before" ]]
rest_get "$collaborator_token" \
  "listening_history_entries?select=id&canonical_track_id=eq.$spotify_url_track_id" \
  "$smoke_tmp/list-history-after.json"
[[ "$(jq 'length' "$smoke_tmp/list-history-after.json")" -eq "$list_history_before" ]]
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=canonical_track_id&canonical_track_id=eq.$spotify_url_track_id" \
  "$smoke_tmp/list-state-after.json"
[[ "$(jq 'length' "$smoke_tmp/list-state-after.json")" -eq "$list_state_before" ]]

stage="music list publication ordering and revision conflicts"
reversed_entries_json="$(jq -nc \
  --arg first "$canonical_track_id" \
  --arg second "$spotify_url_track_id" \
  '[
    {canonical_track_id:$first,note:"Now first"},
    {canonical_track_id:$second,note:"Now second"}
  ]')"
publish_list_body="$(jq -nc \
  --arg list "$music_list_id" \
  --argjson revision "$music_list_revision" \
  --argjson entries "$reversed_entries_json" \
  '{p_list_id:$list,p_title:"Harmony smoke sequence",p_description:"Published atomically.",p_tags:["night","party"],p_is_ranked:true,p_visibility:"followers",p_entries:$entries,p_expected_revision:$revision}')"
rpc "$collaborator_token" save_music_list "$publish_list_body" "$smoke_tmp/music-list-publish.json"
published_list_revision="$(jq -er 'if type == "array" then .[0].entries_revision else .entries_revision end' "$smoke_tmp/music-list-publish.json")"
[[ "$published_list_revision" -gt "$music_list_revision" ]]
rpc "$conductor_token" list_profile_music_lists \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_updated_at\":null,\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/follower-music-lists.json"
jq -e --arg list "$music_list_id" 'length == 1 and .[0].id == $list and .[0].visibility == "followers"' \
  "$smoke_tmp/follower-music-lists.json" >/dev/null
rest_get "$conductor_token" \
  "music_lists?select=id,owner:profiles!music_lists_owner_id_fkey(display_name)&id=eq.$music_list_id" \
  "$smoke_tmp/follower-music-list-client-shape.json"
jq -e --arg list "$music_list_id" 'length == 1 and .[0].id == $list and (.[] | .owner.display_name | length) > 0' \
  "$smoke_tmp/follower-music-list-client-shape.json" >/dev/null

stage="visible exact notification target arrays"
rest_get "$conductor_token" \
  "profiles?select=id,display_name&id=eq.$collaborator_id&limit=1" \
  "$smoke_tmp/visible-notification-profile-target.json"
jq -e --arg profile "$collaborator_id" 'length == 1 and .[0].id == $profile and (.[] | .display_name | length) > 0' "$smoke_tmp/visible-notification-profile-target.json" >/dev/null
rest_get "$conductor_token" \
  "music_reviews?select=id,profile_id&id=eq.$review_id&limit=1" \
  "$smoke_tmp/visible-notification-review-target.json"
jq -e --arg review "$review_id" --arg owner "$collaborator_id" 'length == 1 and .[0].id == $review and .[0].profile_id == $owner' "$smoke_tmp/visible-notification-review-target.json" >/dev/null
rest_get "$conductor_token" \
  "music_lists?select=id,owner_id,title&id=eq.$music_list_id&limit=1" \
  "$smoke_tmp/visible-notification-list-target.json"
jq -e --arg list "$music_list_id" --arg owner "$collaborator_id" 'length == 1 and .[0].id == $list and .[0].owner_id == $owner and (.[] | .title | length) > 0' "$smoke_tmp/visible-notification-list-target.json" >/dev/null
rpc "$conductor_token" list_eavesdrop_broadcasts \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/visible-notification-broadcast-target.json"
jq -e --arg broadcast "$listening_broadcast_id" 'length == 1 and .[0].broadcast_id == $broadcast' "$smoke_tmp/visible-notification-broadcast-target.json" >/dev/null

rpc "$conductor_token" list_music_list_entries \
  "{\"p_list_id\":\"$music_list_id\",\"p_after_position\":null,\"p_limit\":100}" \
  "$smoke_tmp/follower-list-entries.json"
jq -e --arg first "$canonical_track_id" --arg second "$spotify_url_track_id" \
  'length == 2 and .[0].canonical_track_id == $first and .[1].canonical_track_id == $second' \
  "$smoke_tmp/follower-list-entries.json" >/dev/null

stale_list_save_status="$(rpc_status "$collaborator_token" save_music_list \
  "$publish_list_body" "$smoke_tmp/stale-list-save.json")"
[[ "$stale_list_save_status" == "400" || "$stale_list_save_status" == "409" ]]
jq -e '.details == "music_list_revision_conflict" or .detail == "music_list_revision_conflict" or (.message | contains("refresh"))' \
  "$smoke_tmp/stale-list-save.json" >/dev/null

rpc "$collaborator_token" add_music_list_entry \
  "{\"p_list_id\":\"$music_list_id\",\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_note\":\"Encore\",\"p_expected_revision\":$published_list_revision}" \
  "$smoke_tmp/list-entry-add.json"
added_list_revision="$(jq -er '.entries_revision' "$smoke_tmp/list-entry-add.json")"
list_third_entry_id="$(jq -er '.entry.id' "$smoke_tmp/list-entry-add.json")"
duplicate_list_entry_status="$(rpc_status "$collaborator_token" add_music_list_entry \
  "{\"p_list_id\":\"$music_list_id\",\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_note\":\"Duplicate\",\"p_expected_revision\":$added_list_revision}" \
  "$smoke_tmp/duplicate-list-entry.json")"
[[ "$duplicate_list_entry_status" == "400" || "$duplicate_list_entry_status" == "409" ]]

rpc "$collaborator_token" list_music_list_entries \
  "{\"p_list_id\":\"$music_list_id\",\"p_after_position\":null,\"p_limit\":100}" \
  "$smoke_tmp/list-before-reorder.json"
list_first_entry_id="$(jq -er '.[0].id' "$smoke_tmp/list-before-reorder.json")"
list_second_entry_id="$(jq -er '.[1].id' "$smoke_tmp/list-before-reorder.json")"
rpc "$collaborator_token" reorder_music_list_entries \
  "{\"p_list_id\":\"$music_list_id\",\"p_ordered_entry_ids\":[\"$list_third_entry_id\",\"$list_first_entry_id\",\"$list_second_entry_id\"],\"p_expected_revision\":$added_list_revision}" \
  "$smoke_tmp/list-reorder.json"
reordered_list_revision="$(jq -er '.' "$smoke_tmp/list-reorder.json")"
invalid_reorder_status="$(rpc_status "$collaborator_token" reorder_music_list_entries \
  "{\"p_list_id\":\"$music_list_id\",\"p_ordered_entry_ids\":[\"$list_third_entry_id\",\"$list_third_entry_id\",\"$list_second_entry_id\"],\"p_expected_revision\":$reordered_list_revision}" \
  "$smoke_tmp/list-invalid-reorder.json")"
[[ "$invalid_reorder_status" == "400" ]]
rpc "$collaborator_token" list_music_list_entries \
  "{\"p_list_id\":\"$music_list_id\",\"p_after_position\":null,\"p_limit\":100}" \
  "$smoke_tmp/list-after-reorder.json"
jq -e --arg third "$list_third_entry_id" --arg first "$list_first_entry_id" --arg second "$list_second_entry_id" \
  'map(.id) == [$third,$first,$second] and map(.position) == [1,2,3]' \
  "$smoke_tmp/list-after-reorder.json" >/dev/null

stage="music list engagement activity and block privacy"
rpc "$conductor_token" set_music_list_liked \
  "{\"p_list_id\":\"$music_list_id\",\"p_is_liked\":true}" \
  "$smoke_tmp/list-liked.json"
rpc "$conductor_token" set_music_list_liked \
  "{\"p_list_id\":\"$music_list_id\",\"p_is_liked\":true}" \
  "$smoke_tmp/list-liked-repeat.json"
[[ "$(jq -er '.' "$smoke_tmp/list-liked.json")" == "true" ]]
rpc "$conductor_token" add_music_list_comment \
  "{\"p_list_id\":\"$music_list_id\",\"p_body\":\"Great sequence.\"}" \
  "$smoke_tmp/list-comment.json"
music_list_comment_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/list-comment.json")"

stage="production safety reports, notification registration, and Diary filters"
rpc "$collaborator_token" submit_abuse_report \
  "{\"p_target_kind\":\"music_list_comment\",\"p_target_id\":\"$music_list_comment_id\",\"p_reason\":\"spam\",\"p_details\":\"Automated smoke report\"}" \
  "$smoke_tmp/abuse-report.json"
jq -e --arg target "$music_list_comment_id" \
  '(if type == "array" then .[0] else . end) | .target_kind == "music_list_comment" and .target_id == $target and .status == "open" and .target_snapshot.body == "Great sequence."' \
  "$smoke_tmp/abuse-report.json" >/dev/null
duplicate_report_status="$(rpc_status "$collaborator_token" submit_abuse_report \
  "{\"p_target_kind\":\"music_list_comment\",\"p_target_id\":\"$music_list_comment_id\",\"p_reason\":\"spam\",\"p_details\":\"Duplicate\"}" \
  "$smoke_tmp/duplicate-abuse-report.json")"
[[ "$duplicate_report_status" == "409" ]]

rpc "$conductor_token" set_my_notification_preferences \
  '{"p_follows_enabled":true,"p_comments_enabled":false,"p_reactions_enabled":true,"p_sessions_enabled":true,"p_eavesdrop_enabled":false,"p_marketing_enabled":false}' \
  "$smoke_tmp/notification-preferences.json"
jq -e '(if type == "array" then .[0] else . end) | .comments_enabled == false and .eavesdrop_enabled == false and .marketing_enabled == false' \
  "$smoke_tmp/notification-preferences.json" >/dev/null
rpc "$conductor_token" register_notification_device \
  '{"p_device_token":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef","p_apns_environment":"sandbox","p_app_bundle_id":"com.harmony.Harmony","p_device_label":"Smoke iPhone"}' \
  "$smoke_tmp/notification-device.json"
notification_device_id="$(jq -er 'if type == "array" then .[0] else . end' "$smoke_tmp/notification-device.json")"
private_device_status="$(rest_get_status "$conductor_token" "notification_devices?select=id" "$smoke_tmp/private-notification-devices.json")"
[[ "$private_device_status" == "401" || "$private_device_status" == "403" ]]
rpc "$conductor_token" unregister_notification_device \
  "{\"p_device_id\":\"$notification_device_id\"}" \
  "$smoke_tmp/notification-device-unregister.json"
[[ "$(jq -er 'if type == "array" then .[0] else . end' "$smoke_tmp/notification-device-unregister.json")" == "true" ]]

rpc "$conductor_token" search_listening_diary \
  '{"p_profile_id":null,"p_query":null,"p_played_from":null,"p_played_through":null,"p_min_rating":null,"p_max_rating":null,"p_is_relisten":null,"p_tags":null,"p_provider":null,"p_before_played_at":null,"p_before_id":null,"p_limit":10}' \
  "$smoke_tmp/filtered-diary.json"
jq -e 'type == "array" and length <= 10' "$smoke_tmp/filtered-diary.json" >/dev/null
rest_get "$collaborator_token" \
  "social_notifications?select=kind,actor_id,music_list_id,music_list_comment_id&actor_id=eq.$conductor_id&music_list_id=eq.$music_list_id&order=created_at.asc" \
  "$smoke_tmp/list-notifications.json"
jq -e 'length == 2 and ([.[].kind] | sort) == ["music_list_comment","music_list_like"]' \
  "$smoke_tmp/list-notifications.json" >/dev/null
rest_get "$collaborator_token" \
  "social_notifications?select=id,kind,actor:profiles!social_notifications_actor_id_fkey(display_name),review:music_reviews!social_notifications_review_id_fkey(subject_title),music_list:music_lists!social_notifications_music_list_id_fkey(title)&actor_id=eq.$conductor_id&music_list_id=eq.$music_list_id" \
  "$smoke_tmp/list-notifications-client-shape.json"
jq -e 'length == 2 and all(.[]; .actor.display_name | length > 0) and all(.[]; .music_list.title == "Harmony smoke sequence")' \
  "$smoke_tmp/list-notifications-client-shape.json" >/dev/null
rest_get "$collaborator_token" \
  "social_activity_events?select=id,kind,list_id&list_id=eq.$music_list_id" \
  "$smoke_tmp/list-activity.json"
jq -e 'length == 1 and .[0].kind == "list_published"' "$smoke_tmp/list-activity.json" >/dev/null
rpc "$collaborator_token" update_music_list \
  "{\"p_list_id\":\"$music_list_id\",\"p_title\":\"Harmony smoke sequence updated\",\"p_description\":\"No duplicate activity.\",\"p_tags\":[\"night\"],\"p_is_ranked\":false,\"p_visibility\":\"followers\"}" \
  "$smoke_tmp/list-metadata-update.json"
rest_get "$collaborator_token" \
  "social_activity_events?select=id&list_id=eq.$music_list_id" \
  "$smoke_tmp/list-activity-after-edit.json"
[[ "$(jq 'length' "$smoke_tmp/list-activity-after-edit.json")" -eq 1 ]]
rpc "$collaborator_token" delete_music_list_comment \
  "{\"p_comment_id\":\"$music_list_comment_id\"}" \
  "$smoke_tmp/list-comment-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/list-comment-delete.json")" == "true" ]]

stage="rating-only state and authored-review boundary"
blank_rated_review_status="$(rpc_status "$collaborator_token" create_music_review \
  "{\"p_subject_kind\":\"track\",\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_rating\":4.0,\"p_body\":\"   \",\"p_visibility\":\"private\"}" \
  "$smoke_tmp/blank-rated-review.json")"
[[ "$blank_rated_review_status" == "400" ]]
jq -e '.details == "review_body_required"' "$smoke_tmp/blank-rated-review.json" >/dev/null

# Direct table visibility can still encounter a historical rating-only row,
# but every authored-review page must filter all such rows before pagination.
rest_get "$collaborator_token" \
  "music_reviews?select=id,body&profile_id=eq.$collaborator_id&deleted_at=is.null" \
  "$smoke_tmp/all-owner-review-storage.json"
rpc "$collaborator_token" list_my_music_reviews \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/written-owner-reviews.json"
rpc "$collaborator_token" list_profile_music_reviews \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/written-profile-reviews.json"
jq -e 'all(.[]; (.body | gsub("^[[:space:]]+|[[:space:]]+$"; "") | length) > 0)' \
  "$smoke_tmp/written-owner-reviews.json" >/dev/null
jq -e 'all(.[]; (.body | gsub("^[[:space:]]+|[[:space:]]+$"; "") | length) > 0)' \
  "$smoke_tmp/written-profile-reviews.json" >/dev/null
jq -n \
  --slurpfile stored "$smoke_tmp/all-owner-review-storage.json" \
  --slurpfile listed "$smoke_tmp/written-owner-reviews.json" \
  '([$stored[0][] | select((.body | gsub("^[[:space:]]+|[[:space:]]+$"; "") | length) == 0) | .id] - [$listed[0][].id]) | length == ([$stored[0][] | select((.body | gsub("^[[:space:]]+|[[:space:]]+$"; "") | length) == 0)] | length)' \
  >/dev/null
rpc "$collaborator_token" get_my_music_review_stats '{}' \
  "$smoke_tmp/written-review-stats.json"
jq -n \
  --slurpfile reviews "$smoke_tmp/written-owner-reviews.json" \
  --slurpfile stats "$smoke_tmp/written-review-stats.json" \
  '$stats[0][0].review_count == ($reviews[0] | length)' >/dev/null

rest_get "$collaborator_token" \
  "music_reviews?select=id&profile_id=eq.$collaborator_id&canonical_track_id=eq.$cross_isrc_track_id&deleted_at=is.null" \
  "$smoke_tmp/rating-only-reviews-before.json"
rest_get "$collaborator_token" \
  "social_activity_events?select=id&actor_id=eq.$collaborator_id" \
  "$smoke_tmp/rating-only-activity-before.json"
rpc "$collaborator_token" save_track_rating_with_optional_diary \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_rating\":3.5,\"p_is_loved\":false}" \
  "$smoke_tmp/rating-only-state.json"
jq -e --arg track "$cross_isrc_track_id" \
  'length == 1 and .[0].diary_entry_id == null and .[0].canonical_track_id == $track and .[0].has_listened == true and .[0].default_rating == 3.5 and .[0].is_loved == false and .[0].want_to_listen == false and (.[0].state_updated_at | length) > 0' \
  "$smoke_tmp/rating-only-state.json" >/dev/null
rest_get "$collaborator_token" \
  "music_reviews?select=id&profile_id=eq.$collaborator_id&canonical_track_id=eq.$cross_isrc_track_id&deleted_at=is.null" \
  "$smoke_tmp/rating-only-reviews-after.json"
rest_get "$collaborator_token" \
  "social_activity_events?select=id&actor_id=eq.$collaborator_id" \
  "$smoke_tmp/rating-only-activity-after.json"
[[ "$(jq 'length' "$smoke_tmp/rating-only-reviews-after.json")" -eq "$(jq 'length' "$smoke_tmp/rating-only-reviews-before.json")" ]]
[[ "$(jq 'length' "$smoke_tmp/rating-only-activity-after.json")" -eq "$(jq 'length' "$smoke_tmp/rating-only-activity-before.json")" ]]

rating_diary_played_at="$(date -u -v-2S '+%Y-%m-%dT%H:%M:%SZ')"
rest_get "$collaborator_token" \
  "listening_history_entries?select=id&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/rating-diary-before.json"
rest_get "$collaborator_token" \
  "social_activity_events?select=id&actor_id=eq.$collaborator_id&kind=eq.diary_logged" \
  "$smoke_tmp/rating-diary-activity-before.json"
rpc "$collaborator_token" save_track_rating_with_optional_diary \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_rating\":4.0,\"p_is_loved\":true,\"p_provider\":\"apple_music\",\"p_provider_subject_id\":\"harmony-cross-isrc-apple\",\"p_diary_played_at\":\"$rating_diary_played_at\",\"p_diary_visibility\":\"followers\",\"p_is_relisten\":true,\"p_tags\":[\" Live \"],\"p_diary_rating\":1.5}" \
  "$smoke_tmp/rating-with-diary.json"
rating_diary_id="$(jq -er '.[0].diary_entry_id' "$smoke_tmp/rating-with-diary.json")"
jq -e --arg track "$cross_isrc_track_id" \
  'length == 1 and .[0].canonical_track_id == $track and .[0].default_rating == 4.0 and .[0].is_loved == true and .[0].has_listened == true and .[0].want_to_listen == false' \
  "$smoke_tmp/rating-with-diary.json" >/dev/null
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/rating-with-diary-row.json"
jq -e --arg entry "$rating_diary_id" \
  'map(select(.id == $entry)) | length == 1 and .[0].rating == 1.5 and .[0].review_id == null and .[0].is_relisten == true and .[0].tags == ["live"]' \
  "$smoke_tmp/rating-with-diary-row.json" >/dev/null
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=default_rating,is_loved,has_listened,want_to_listen&canonical_track_id=eq.$cross_isrc_track_id" \
  "$smoke_tmp/rating-with-diary-current-state.json"
jq -e 'length == 1 and .[0].default_rating == 4.0 and .[0].is_loved == true and .[0].has_listened == true and .[0].want_to_listen == false' \
  "$smoke_tmp/rating-with-diary-current-state.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_history_entries?select=id&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/rating-diary-after.json"
rest_get "$collaborator_token" \
  "social_activity_events?select=id&actor_id=eq.$collaborator_id&kind=eq.diary_logged" \
  "$smoke_tmp/rating-diary-activity-after.json"
[[ "$(jq 'length' "$smoke_tmp/rating-diary-after.json")" -eq "$(( $(jq 'length' "$smoke_tmp/rating-diary-before.json") + 1 ))" ]]
[[ "$(jq 'length' "$smoke_tmp/rating-diary-activity-after.json")" -eq "$(( $(jq 'length' "$smoke_tmp/rating-diary-activity-before.json") + 1 ))" ]]

stage="atomic review and optional Diary authoring"
atomic_played_at="$history_played_at"
rpc "$collaborator_token" create_track_review_with_optional_diary \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_body\":\"Atomic written-only review.\",\"p_review_visibility\":\"private\",\"p_diary_played_at\":\"$atomic_played_at\",\"p_diary_visibility\":\"private\",\"p_diary_rating\":1.5}" \
  "$smoke_tmp/atomic-unrated-review.json"
atomic_unrated_review_id="$(jq -er 'if type == "array" then .[0].review_id else .review_id end' "$smoke_tmp/atomic-unrated-review.json")"
atomic_unrated_diary_id="$(jq -er 'if type == "array" then .[0].diary_entry_id else .diary_entry_id end' "$smoke_tmp/atomic-unrated-review.json")"
rest_get "$collaborator_token" \
  "music_reviews?select=id,rating,body&id=eq.$atomic_unrated_review_id" \
  "$smoke_tmp/atomic-unrated-review-row.json"
jq -e 'length == 1 and .[0].rating == null and .[0].body == "Atomic written-only review."' \
  "$smoke_tmp/atomic-unrated-review-row.json" >/dev/null
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/atomic-unrated-diary-row.json"
jq -e --arg entry "$atomic_unrated_diary_id" --arg review "$atomic_unrated_review_id" \
  'map(select(.id == $entry)) | length == 1 and .[0].rating == 1.5 and .[0].review_id == $review' \
  "$smoke_tmp/atomic-unrated-diary-row.json" >/dev/null
empty_atomic_review_status="$(rpc_status "$collaborator_token" create_track_review_with_optional_diary \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_rating\":4.0,\"p_body\":\"  \"}" \
  "$smoke_tmp/atomic-empty-unrated-review.json")"
[[ "$empty_atomic_review_status" == "400" ]]
jq -e '.details == "review_body_required"' "$smoke_tmp/atomic-empty-unrated-review.json" >/dev/null
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$atomic_unrated_review_id\"}" \
  "$smoke_tmp/atomic-unrated-review-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/atomic-unrated-review-delete.json")" == "true" ]]
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/atomic-unrated-diary-after-review-delete.json"
jq -e --arg entry "$atomic_unrated_diary_id" 'map(select(.id == $entry)) | length == 1 and .[0].rating == 1.5 and .[0].review_id == null' \
  "$smoke_tmp/atomic-unrated-diary-after-review-delete.json" >/dev/null
rpc "$collaborator_token" create_track_review_with_optional_diary \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_provider\":\"apple_music\",\"p_provider_subject_id\":\"harmony-cross-isrc-apple\",\"p_rating\":4.5,\"p_body\":\"One action, two independent Harmony records.\",\"p_review_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":true,\"p_diary_played_at\":\"$atomic_played_at\",\"p_diary_visibility\":\"followers\",\"p_is_relisten\":true,\"p_tags\":[\" Road Trip \",\"road trip\",\"NIGHT\"],\"p_diary_rating\":2.0}" \
  "$smoke_tmp/atomic-review-diary.json"
atomic_review_id="$(jq -er 'if type == "array" then .[0].review_id else .review_id end' "$smoke_tmp/atomic-review-diary.json")"
atomic_diary_id="$(jq -er 'if type == "array" then .[0].diary_entry_id else .diary_entry_id end' "$smoke_tmp/atomic-review-diary.json")"
rest_get "$collaborator_token" \
  "music_reviews?select=id,rating,is_loved,visibility,canonical_track_id&id=eq.$atomic_review_id" \
  "$smoke_tmp/atomic-review.json"
jq -e --arg track "$cross_isrc_track_id" \
  'length == 1 and .[0].canonical_track_id == $track and .[0].rating == 4.5 and .[0].is_loved == true and .[0].visibility == "followers"' \
  "$smoke_tmp/atomic-review.json" >/dev/null
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/atomic-diary.json"
jq -e --arg entry "$atomic_diary_id" --arg review "$atomic_review_id" --arg track "$cross_isrc_track_id" \
  'map(select(.id == $entry)) | length == 1 and .[0].canonical_tracks.id == $track and .[0].review_id == $review and .[0].rating == 2.0 and .[0].visibility == "followers" and .[0].is_relisten == true and .[0].source == "manual" and .[0].tags == ["road trip","night"]' \
  "$smoke_tmp/atomic-diary.json" >/dev/null
atomic_persisted_played_at="$(jq -er --arg entry "$atomic_diary_id" '.[] | select(.id == $entry) | .played_at' "$smoke_tmp/atomic-diary.json")"
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=default_rating,is_loved,has_listened&canonical_track_id=eq.$cross_isrc_track_id" \
  "$smoke_tmp/atomic-current-state.json"
jq -e 'length == 1 and .[0].default_rating == 4.5 and .[0].is_loved == true and .[0].has_listened == true' \
  "$smoke_tmp/atomic-current-state.json" >/dev/null

stage="linked review activity card deduplication"
# Both raw events are durable, but the single atomic authoring action appears
# as one review card. The RPC applies suppression before its one-row LIMIT.
rest_get "$collaborator_token" \
  "social_activity_events?select=id,kind,diary_entry_id&diary_entry_id=eq.$atomic_diary_id" \
  "$smoke_tmp/atomic-diary-raw-activity.json"
atomic_diary_activity_id="$(jq -er '.[0].id' "$smoke_tmp/atomic-diary-raw-activity.json")"
jq -e --arg entry "$atomic_diary_id" 'length == 1 and .[0].kind == "diary_logged" and .[0].diary_entry_id == $entry' "$smoke_tmp/atomic-diary-raw-activity.json" >/dev/null
rest_get "$collaborator_token" \
  "social_activity_events?select=id,kind,review_id&review_id=eq.$atomic_review_id" \
  "$smoke_tmp/atomic-review-raw-activity.json"
atomic_review_activity_id="$(jq -er '.[0].id' "$smoke_tmp/atomic-review-raw-activity.json")"
jq -e --arg review "$atomic_review_id" 'length == 1 and .[0].kind == "review_published" and .[0].review_id == $review' "$smoke_tmp/atomic-review-raw-activity.json" >/dev/null
rpc "$conductor_token" list_following_activity \
  '{"p_before_published_at":null,"p_before_id":null,"p_limit":1}' \
  "$smoke_tmp/linked-activity-review-preferred.json"
jq -e --arg event "$atomic_review_activity_id" 'length == 1 and .[0].id == $event and .[0].kind == "review_published"' "$smoke_tmp/linked-activity-review-preferred.json" >/dev/null

rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$atomic_review_id\",\"p_rating\":4.5,\"p_body\":\"One action, two independent Harmony records.\",\"p_visibility\":\"private\",\"p_contains_spoilers\":false,\"p_is_loved\":true}" \
  "$smoke_tmp/atomic-review-private-for-activity.json"
rpc "$conductor_token" list_following_activity \
  '{"p_before_published_at":null,"p_before_id":null,"p_limit":1}' \
  "$smoke_tmp/linked-activity-diary-fallback.json"
jq -e --arg event "$atomic_diary_activity_id" 'length == 1 and .[0].id == $event and .[0].kind == "diary_logged"' "$smoke_tmp/linked-activity-diary-fallback.json" >/dev/null
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$atomic_review_id\",\"p_rating\":4.5,\"p_body\":\"One action, two independent Harmony records.\",\"p_visibility\":\"followers\",\"p_contains_spoilers\":false,\"p_is_loved\":true}" \
  "$smoke_tmp/atomic-review-restored-for-activity.json"
rpc "$conductor_token" list_following_activity \
  '{"p_before_published_at":null,"p_before_id":null,"p_limit":1}' \
  "$smoke_tmp/linked-activity-review-restored.json"
jq -e --arg event "$atomic_review_activity_id" 'length == 1 and .[0].id == $event and .[0].kind == "review_published"' "$smoke_tmp/linked-activity-review-restored.json" >/dev/null

stage="atomic review and Diary validation"
no_diary_metadata_status="$(rpc_status "$collaborator_token" create_track_review_with_optional_diary \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_rating\":3.0,\"p_body\":\"Invalid metadata.\",\"p_diary_played_at\":null,\"p_is_relisten\":true}" \
  "$smoke_tmp/atomic-no-diary-metadata.json")"
[[ "$no_diary_metadata_status" == "400" ]]
provider_mismatch_status="$(rpc_status "$collaborator_token" create_track_review_with_optional_diary \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_provider\":\"apple_music\",\"p_provider_subject_id\":\"harmony-smoke-apple-track\",\"p_rating\":3.0,\"p_body\":\"Invalid provider mapping.\"}" \
  "$smoke_tmp/atomic-provider-mismatch.json")"
[[ "$provider_mismatch_status" == "400" ]]

stage="atomic review and Diary rollback"
variant_studio_track_id="$(jq -er '.' "$smoke_tmp/variant-studio.json")"
late_review_failure_status="$(rpc_status "$collaborator_token" create_track_review_with_optional_diary \
  "{\"p_canonical_track_id\":\"$variant_studio_track_id\",\"p_provider\":\"spotify\",\"p_provider_subject_id\":\"spotify:track:harmony-variant-studio\",\"p_rating\":4.2,\"p_body\":\"The review validation must roll back the Diary.\",\"p_review_visibility\":\"followers\",\"p_diary_played_at\":\"$atomic_played_at\",\"p_diary_visibility\":\"followers\",\"p_is_relisten\":false,\"p_tags\":[\"rollback\"],\"p_diary_rating\":2.5}" \
  "$smoke_tmp/atomic-late-failure.json")"
[[ "$late_review_failure_status" == "400" ]]
rest_get "$collaborator_token" \
  "music_reviews?select=id&profile_id=eq.$collaborator_id&canonical_track_id=eq.$variant_studio_track_id" \
  "$smoke_tmp/atomic-rollback-reviews.json"
rest_get "$collaborator_token" \
  "listening_history_entries?select=id&profile_id=eq.$collaborator_id&canonical_track_id=eq.$variant_studio_track_id" \
  "$smoke_tmp/atomic-rollback-diary.json"
rest_get "$collaborator_token" \
  "profile_track_subject_states?select=canonical_track_id&profile_id=eq.$collaborator_id&canonical_track_id=eq.$variant_studio_track_id" \
  "$smoke_tmp/atomic-rollback-state.json"
[[ "$(jq 'length' "$smoke_tmp/atomic-rollback-reviews.json")" -eq 0 ]]
[[ "$(jq 'length' "$smoke_tmp/atomic-rollback-diary.json")" -eq 0 ]]
[[ "$(jq 'length' "$smoke_tmp/atomic-rollback-state.json")" -eq 0 ]]

stage="privacy-safe member profile overview and Ratings"
# Exercise the unified Loved shelf with a real album as well as loved tracks.
rpc "$collaborator_token" set_my_album_subject_state \
  "{\"p_canonical_album_id\":\"$album_canonical_id\",\"p_has_listened\":true,\"p_default_rating\":2.0,\"p_is_loved\":true,\"p_want_to_listen\":false}" \
  "$smoke_tmp/member-loved-album-state.json"
# The owner always sees current ratings, while the accepted follower still
# sees an empty Ratings shelf until the owner explicitly publishes it.
rpc "$collaborator_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/member-overview-owner.json"
jq -e --arg profile "$collaborator_id" '
  (if type == "array" then .[0] else . end)
  | .profile_id == $profile and .is_self == true
  and .ratings_visible == true and .rating_count > 0 and .average_rating != null
  and .written_review_count > 0 and .diary_entry_count > 0
  and .loved_music_count > 0 and .music_list_count > 0
' "$smoke_tmp/member-overview-owner.json" >/dev/null
rpc "$conductor_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/member-overview-private-ratings.json"
jq -e --arg profile "$collaborator_id" '
  (if type == "array" then .[0] else . end)
  | .profile_id == $profile and .is_self == false
  and .viewer_follows == true and .outgoing_follow_state == "accepted"
  and .ratings_visible == false and .rating_count == 0 and .average_rating == null
  and .written_review_count > 0
  and .diary_entry_count > 0 and .loved_music_count > 0
  and .music_list_count > 0
' "$smoke_tmp/member-overview-private-ratings.json" >/dev/null
rpc "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\",\"p_before_updated_at\":null,\"p_before_subject_kind\":null,\"p_before_subject_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/member-private-ratings-page.json"
[[ "$(jq 'length' "$smoke_tmp/member-private-ratings-page.json")" -eq 0 ]]
rpc "$conductor_token" get_profile_rating_distribution \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\"}" \
  "$smoke_tmp/member-private-rating-distribution.json"
[[ "$(jq 'length' "$smoke_tmp/member-private-rating-distribution.json")" -eq 0 ]]

# Owner pages are narrow projections. In particular, none of the owner-only
# has_listened/is_loved/want_to_listen fields cross the RPC boundary.
rpc "$collaborator_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\",\"p_before_updated_at\":null,\"p_before_subject_kind\":null,\"p_before_subject_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/member-owner-ratings-page.json"
jq -e '
  length > 1
  and all(.[];
    (keys | sort) == ["profile_id","rating","subject","subject_id","subject_kind","updated_at"]
    and (.subject_kind == "track" or .subject_kind == "album")
    and .rating >= 0.5 and .rating <= 5.0
    and (if .subject_kind == "track" then
      (.subject.provider_tracks | length) > 0
    else
      (.subject | has("upc"))
      and (.subject.provider_albums | length) > 0
      and all(.subject.provider_albums[];
        .identity_basis == "provider" or .identity_basis == "upc"
      )
    end)
    and (.subject | has("has_listened") | not)
    and (.subject | has("is_loved") | not)
    and (.subject | has("want_to_listen") | not)
  )
' "$smoke_tmp/member-owner-ratings-page.json" >/dev/null
rpc "$collaborator_token" get_profile_rating_distribution \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\"}" \
  "$smoke_tmp/member-owner-rating-distribution.json"
jq -e '
  . as $rows | length == 10
  and map(.rating) == [0.5,1,1.5,2,2.5,3,3.5,4,4.5,5]
  and all($rows[]; .profile_id == $rows[0].profile_id and .scope == "all" and .total_ratings == $rows[0].total_ratings and .average_rating == $rows[0].average_rating)
  and (map(.rating_count) | add) == $rows[0].total_ratings
' "$smoke_tmp/member-owner-rating-distribution.json" >/dev/null

rpc "$collaborator_token" list_profile_loved_music \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\",\"p_before_updated_at\":null,\"p_before_subject_kind\":null,\"p_before_subject_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/member-owner-loved-page.json"
jq -e '
  length > 1
  and any(.[]; .subject_kind == "track" and (.subject.provider_tracks | length) > 0)
  and any(.[];
    .subject_kind == "album"
    and (.subject | has("upc"))
    and (.subject.provider_albums | length) > 0
    and all(.subject.provider_albums[];
      .identity_basis == "provider" or .identity_basis == "upc"
    )
  )
  and all(.[]; (keys | sort) == ["profile_id","subject","subject_id","subject_kind","updated_at"] and (.subject | has("is_loved") | not))
' "$smoke_tmp/member-owner-loved-page.json" >/dev/null

rest_patch "$collaborator_token" \
  "profile_social_settings?profile_id=eq.$collaborator_id" \
  '{"rating_visibility":"followers"}' \
  "$smoke_tmp/member-ratings-published.json"
jq -e 'length == 1 and .[0].rating_visibility == "followers"' \
  "$smoke_tmp/member-ratings-published.json" >/dev/null
rpc "$conductor_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/member-overview-visible-ratings.json"
member_visible_rating_count="$(jq -er '(if type == "array" then .[0] else . end) | select(.ratings_visible == true) | .rating_count' "$smoke_tmp/member-overview-visible-ratings.json")"
[[ "$member_visible_rating_count" -eq "$(jq 'length' "$smoke_tmp/member-owner-ratings-page.json")" ]]
rpc "$conductor_token" get_profile_rating_distribution \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\"}" \
  "$smoke_tmp/member-visible-rating-distribution.json"
jq -e --argjson expected "$member_visible_rating_count" '
  length == 10 and .[0].total_ratings == $expected
  and (map(.rating_count) | add) == $expected
' "$smoke_tmp/member-visible-rating-distribution.json" >/dev/null
rpc "$conductor_token" list_profile_loved_music \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\",\"p_before_updated_at\":null,\"p_before_subject_kind\":null,\"p_before_subject_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/member-follower-loved-page.json"
jq -e --slurpfile owner "$smoke_tmp/member-owner-loved-page.json" '
  length == ($owner[0] | length) and any(.[]; .subject_kind == "album")
' "$smoke_tmp/member-follower-loved-page.json" >/dev/null

rpc "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"ALL\",\"p_before_updated_at\":null,\"p_before_subject_kind\":null,\"p_before_subject_id\":null,\"p_limit\":1}" \
  "$smoke_tmp/member-ratings-first-page.json"
member_rating_cursor_updated_at="$(jq -er '.[0].updated_at' "$smoke_tmp/member-ratings-first-page.json")"
member_rating_cursor_kind="$(jq -er '.[0].subject_kind' "$smoke_tmp/member-ratings-first-page.json")"
member_rating_cursor_id="$(jq -er '.[0].subject_id' "$smoke_tmp/member-ratings-first-page.json")"
rpc "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\",\"p_before_updated_at\":\"$member_rating_cursor_updated_at\",\"p_before_subject_kind\":\"$member_rating_cursor_kind\",\"p_before_subject_id\":\"$member_rating_cursor_id\",\"p_limit\":100}" \
  "$smoke_tmp/member-ratings-second-page.json"
jq -e --arg first "$member_rating_cursor_id" --argjson expected "$((member_visible_rating_count - 1))" '
  length == $expected and all(.[]; .subject_id != $first)
' "$smoke_tmp/member-ratings-second-page.json" >/dev/null
rpc "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"album\",\"p_before_updated_at\":null,\"p_before_subject_kind\":null,\"p_before_subject_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/member-album-ratings-page.json"
jq -e 'length > 0 and all(.[]; .subject_kind == "album" and .subject.title != null)' \
  "$smoke_tmp/member-album-ratings-page.json" >/dev/null

# A merely requested follow never gains Ratings access.
rpc "$directory_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/member-requested-overview.json"
jq -e '
  (if type == "array" then .[0] else . end)
  | .viewer_follows == false and .outgoing_follow_state == "requested"
  and .ratings_visible == false and .rating_count == 0 and .average_rating == null
' "$smoke_tmp/member-requested-overview.json" >/dev/null
rpc "$directory_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"all\",\"p_limit\":100}" \
  "$smoke_tmp/member-requested-ratings-page.json"
[[ "$(jq 'length' "$smoke_tmp/member-requested-ratings-page.json")" -eq 0 ]]

partial_member_rating_cursor_status="$(rpc_status "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_updated_at\":\"$member_rating_cursor_updated_at\",\"p_before_subject_kind\":null,\"p_before_subject_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/member-partial-rating-cursor.json")"
[[ "$partial_member_rating_cursor_status" == "400" ]]
invalid_member_rating_scope_status="$(rpc_status "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"playlist\",\"p_limit\":50}" \
  "$smoke_tmp/member-invalid-rating-scope.json")"
[[ "$invalid_member_rating_scope_status" == "400" ]]
member_rating_scope_cursor_mismatch_status="$(rpc_status "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_subject_kind\":\"album\",\"p_before_updated_at\":\"$member_rating_cursor_updated_at\",\"p_before_subject_kind\":\"track\",\"p_before_subject_id\":\"$member_rating_cursor_id\",\"p_limit\":50}" \
  "$smoke_tmp/member-rating-scope-cursor-mismatch.json")"
[[ "$member_rating_scope_cursor_mismatch_status" == "400" ]]
oversized_member_rating_page_status="$(rpc_status "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_limit\":101}" \
  "$smoke_tmp/member-oversized-rating-page.json")"
[[ "$oversized_member_rating_page_status" == "400" ]]
missing_member_id="$(new_uuid)"
missing_member_overview_status="$(rpc_status "$conductor_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$missing_member_id\"}" \
  "$smoke_tmp/member-missing-overview.json")"
[[ "$missing_member_overview_status" == "401" || "$missing_member_overview_status" == "403" ]]
missing_member_ratings_status="$(rpc_status "$conductor_token" list_profile_ratings \
  "{\"p_profile_id\":\"$missing_member_id\",\"p_limit\":50}" \
  "$smoke_tmp/member-missing-ratings.json")"
[[ "$missing_member_ratings_status" == "401" || "$missing_member_ratings_status" == "403" ]]

# Either-direction block rejects the exact profile destination and its Ratings
# RPC instead of presenting a misleading all-zero profile.
rpc "$directory_token" block_social_profile \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/member-profile-block.json"
blocked_member_overview_status="$(rpc_status "$directory_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/member-blocked-overview.json")"
[[ "$blocked_member_overview_status" == "$missing_member_overview_status" ]]
jq -e --slurpfile missing "$smoke_tmp/member-missing-overview.json" '
  .code == $missing[0].code and .message == $missing[0].message
' "$smoke_tmp/member-blocked-overview.json" >/dev/null
reverse_blocked_member_overview_status="$(rpc_status "$collaborator_token" get_member_profile_overview \
  "{\"p_profile_id\":\"$directory_id\"}" \
  "$smoke_tmp/member-reverse-blocked-overview.json")"
[[ "$reverse_blocked_member_overview_status" == "$missing_member_overview_status" ]]
jq -e --slurpfile missing "$smoke_tmp/member-missing-overview.json" '
  .code == $missing[0].code and .message == $missing[0].message
' "$smoke_tmp/member-reverse-blocked-overview.json" >/dev/null
blocked_member_ratings_status="$(rpc_status "$collaborator_token" list_profile_ratings \
  "{\"p_profile_id\":\"$directory_id\",\"p_limit\":50}" \
  "$smoke_tmp/member-reverse-blocked-ratings.json")"
[[ "$blocked_member_ratings_status" == "$missing_member_ratings_status" ]]
jq -e --slurpfile missing "$smoke_tmp/member-missing-ratings.json" '
  .code == $missing[0].code and .message == $missing[0].message
' "$smoke_tmp/member-reverse-blocked-ratings.json" >/dev/null
rpc "$directory_token" unblock_social_profile \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/member-profile-unblock.json"

stage="social block enforcement"
rpc "$conductor_token" add_review_comment \
  "{\"p_review_id\":\"$review_id\",\"p_body\":\"Block privacy fixture.\"}" \
  "$smoke_tmp/block-privacy-review-comment.json"
blocked_author_comment_id="$(jq -er 'if type == "array" then .[0].id else .id end' "$smoke_tmp/block-privacy-review-comment.json")"
rpc "$conductor_token" toggle_review_reaction \
  "{\"p_review_id\":\"$review_id\",\"p_kind\":\"heart\"}" \
  "$smoke_tmp/block-privacy-review-reaction.json"
[[ "$(jq -er '.' "$smoke_tmp/block-privacy-review-reaction.json")" == "true" ]]

stage="notification keyset pagination and exhaustive unread count"
rpc "$collaborator_token" list_social_notifications \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":2}' \
  "$smoke_tmp/notification-first-page.json"
notification_first_page_count="$(jq 'length' "$smoke_tmp/notification-first-page.json")"
[[ "$notification_first_page_count" -eq 2 ]]
jq -e '.[0].created_at > .[1].created_at or (.[0].created_at == .[1].created_at and .[0].id > .[1].id)' "$smoke_tmp/notification-first-page.json" >/dev/null
notification_cursor_created_at="$(jq -er '.[-1].created_at' "$smoke_tmp/notification-first-page.json")"
notification_cursor_id="$(jq -er '.[-1].id' "$smoke_tmp/notification-first-page.json")"
rpc "$collaborator_token" list_social_notifications \
  "{\"p_before_created_at\":\"$notification_cursor_created_at\",\"p_before_id\":\"$notification_cursor_id\",\"p_limit\":2}" \
  "$smoke_tmp/notification-second-page.json"
jq -e --slurpfile first "$smoke_tmp/notification-first-page.json" 'length == 2 and ([.[].id] - [$first[0][0].id, $first[0][1].id] | length) == 2' "$smoke_tmp/notification-second-page.json" >/dev/null
jq -e --arg created "$notification_cursor_created_at" --arg id "$notification_cursor_id" 'all(.[]; .created_at < $created or (.created_at == $created and .id < $id))' "$smoke_tmp/notification-second-page.json" >/dev/null
rpc "$collaborator_token" list_social_notifications \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/all-visible-notifications.json"
expected_unread_notification_count="$(jq '[.[] | select(.read_at == null)] | length' "$smoke_tmp/all-visible-notifications.json")"
blocked_notification_id="$(jq -er --arg actor "$conductor_id" '.[] | select(.actor_id == $actor and .read_at == null) | .id' "$smoke_tmp/all-visible-notifications.json" | head -1)"
rpc "$collaborator_token" count_unread_social_notifications '{}' \
  "$smoke_tmp/unread-notification-count.json"
[[ "$(jq -er '.' "$smoke_tmp/unread-notification-count.json")" -eq "$expected_unread_notification_count" ]]
rpc "$conductor_token" list_social_notifications \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/stranger-notification-page.json"
jq -e --arg recipient "$conductor_id" 'length >= 1 and all(.[]; .recipient_id == $recipient)' "$smoke_tmp/stranger-notification-page.json" >/dev/null
partial_notification_cursor_status="$(rpc_status "$collaborator_token" list_social_notifications \
  "{\"p_before_created_at\":\"$notification_cursor_created_at\",\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/partial-notification-cursor.json")"
[[ "$partial_notification_cursor_status" == "400" ]]
oversized_notification_page_status="$(rpc_status "$collaborator_token" list_social_notifications \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":101}' \
  "$smoke_tmp/oversized-notification-page.json")"
[[ "$oversized_notification_page_status" == "400" ]]
zero_notification_page_status="$(rpc_status "$collaborator_token" list_social_notifications \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":0}' \
  "$smoke_tmp/zero-notification-page.json")"
[[ "$zero_notification_page_status" == "400" ]]
rest_get "$collaborator_token" \
  "social_notifications?select=id&kind=eq.review_reaction&actor_id=eq.$conductor_id&review_id=eq.$review_id" \
  "$smoke_tmp/deduplicated-review-reaction-notification.json"
[[ "$(jq 'length' "$smoke_tmp/deduplicated-review-reaction-notification.json")" -eq 1 ]]

rpc "$collaborator_token" block_social_profile \
  "{\"p_profile_id\":\"$conductor_id\"}" \
  "$smoke_tmp/block.json"
rest_get "$conductor_token" \
  "listening_presence?select=profile_id&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/blocked-presence.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-presence.json")" -eq 0 ]]
rest_get "$conductor_token" \
  "listening_history_entries?select=id&id=eq.$history_entry_id" \
  "$smoke_tmp/blocked-history.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-history.json")" -eq 0 ]]
rest_get "$conductor_token" \
  "profiles?select=id&id=eq.$collaborator_id&limit=1" \
  "$smoke_tmp/blocked-profile.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-profile.json")" -eq 0 ]]
rest_get "$conductor_token" \
  "music_reviews?select=id&id=eq.$review_id" \
  "$smoke_tmp/blocked-review.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-review.json")" -eq 0 ]]
rest_get "$conductor_token" \
  "music_reviews?select=id&id=eq.$album_review_id" \
  "$smoke_tmp/blocked-album-review.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-album-review.json")" -eq 0 ]]
rpc "$conductor_token" list_following_reviews \
  '{"p_subject_kind":"all","p_before_created_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/blocked-following-review-page.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-following-review-page.json")" -eq 0 ]]
rest_get "$conductor_token" \
  "music_lists?select=id&id=eq.$music_list_id" \
  "$smoke_tmp/blocked-music-list.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-music-list.json")" -eq 0 ]]
rpc "$conductor_token" list_eavesdrop_broadcasts \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/blocked-notification-broadcast-target.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-notification-broadcast-target.json")" -eq 0 ]]
rpc "$conductor_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/blocked-notification-broadcast-snapshot.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-notification-broadcast-snapshot.json")" -eq 0 ]]
blocked_list_entries_status="$(rpc_status "$conductor_token" list_music_list_entries \
  "{\"p_list_id\":\"$music_list_id\",\"p_after_position\":null,\"p_limit\":100}" \
  "$smoke_tmp/blocked-music-list-entries.json")"
[[ "$blocked_list_entries_status" == "400" || "$blocked_list_entries_status" == "403" || "$blocked_list_entries_status" == "404" ]]
rpc "$conductor_token" list_following_activity \
  '{"p_before_published_at":null,"p_before_id":null,"p_limit":50}' \
  "$smoke_tmp/blocked-activity-page.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-activity-page.json")" -eq 0 ]]
rpc "$conductor_token" list_profile_listening_diary \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_played_at\":null,\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/blocked-profile-diary.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-profile-diary.json")" -eq 0 ]]
rpc "$conductor_token" list_visible_listening_diary_entries \
  "{\"p_entry_ids\":[\"$history_entry_id\"]}" \
  "$smoke_tmp/blocked-activity-diary.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-activity-diary.json")" -eq 0 ]]
rpc "$conductor_token" list_profile_music_reviews \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/blocked-profile-reviews.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-profile-reviews.json")" -eq 0 ]]
rpc "$conductor_token" list_profile_loved_tracks \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_updated_at\":null,\"p_before_canonical_track_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/blocked-profile-loved.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-profile-loved.json")" -eq 0 ]]

stage="blocked child social content and exhaustive engagement"
rest_get "$collaborator_token" \
  "review_comments?select=id,author_id&review_id=eq.$review_id&order=created_at.asc" \
  "$smoke_tmp/owner-blocked-review-comments.json"
jq -e --arg owner "$collaborator_id" --arg comment "$owner_comment_id" 'length == 1 and .[0].id == $comment and .[0].author_id == $owner' "$smoke_tmp/owner-blocked-review-comments.json" >/dev/null
rest_get "$collaborator_token" \
  "review_reactions?select=profile_id,kind&review_id=eq.$review_id" \
  "$smoke_tmp/owner-blocked-review-reactions.json"
[[ "$(jq 'length' "$smoke_tmp/owner-blocked-review-reactions.json")" -eq 0 ]]
rpc "$collaborator_token" list_review_comments \
  "{\"p_review_id\":\"$review_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/owner-blocked-review-comment-page.json"
jq -e --arg comment "$owner_comment_id" 'length == 1 and .[0].id == $comment' "$smoke_tmp/owner-blocked-review-comment-page.json" >/dev/null
rpc "$collaborator_token" get_review_engagement \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/owner-blocked-review-engagement.json"
jq -e '.heart_count == 1 and .comment_count == 2 and .viewer_has_hearted == false' "$smoke_tmp/owner-blocked-review-engagement.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_broadcast_comments?select=id,author_id&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/owner-blocked-broadcast-comments.json"
[[ "$(jq 'length' "$smoke_tmp/owner-blocked-broadcast-comments.json")" -eq 0 ]]
rest_get "$collaborator_token" \
  "listening_broadcast_reactions?select=profile_id,kind&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/owner-blocked-broadcast-reactions.json"
[[ "$(jq 'length' "$smoke_tmp/owner-blocked-broadcast-reactions.json")" -eq 0 ]]
blocked_review_comment_status="$(rpc_status "$conductor_token" add_review_comment \
  "{\"p_review_id\":\"$review_id\",\"p_body\":\"Blocked comment must fail.\"}" \
  "$smoke_tmp/blocked-review-comment-write.json")"
[[ "$blocked_review_comment_status" == "400" || "$blocked_review_comment_status" == "403" || "$blocked_review_comment_status" == "404" ]]
blocked_review_reaction_status="$(rpc_status "$conductor_token" toggle_review_reaction \
  "{\"p_review_id\":\"$review_id\",\"p_kind\":\"fire\"}" \
  "$smoke_tmp/blocked-review-reaction-write.json")"
[[ "$blocked_review_reaction_status" == "400" || "$blocked_review_reaction_status" == "403" || "$blocked_review_reaction_status" == "404" ]]
blocked_broadcast_comment_status="$(rpc_status "$conductor_token" add_listening_broadcast_comment \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_body\":\"Blocked broadcast comment must fail.\"}" \
  "$smoke_tmp/blocked-broadcast-comment-write.json")"
[[ "$blocked_broadcast_comment_status" == "400" || "$blocked_broadcast_comment_status" == "403" || "$blocked_broadcast_comment_status" == "404" ]]
blocked_broadcast_reaction_status="$(rpc_status "$conductor_token" toggle_listening_broadcast_reaction \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_kind\":\"fire\"}" \
  "$smoke_tmp/blocked-broadcast-reaction-write.json")"
[[ "$blocked_broadcast_reaction_status" == "400" || "$blocked_broadcast_reaction_status" == "403" || "$blocked_broadcast_reaction_status" == "404" ]]
rest_get "$collaborator_token" \
  "social_notifications?select=id&actor_id=eq.$conductor_id" \
  "$smoke_tmp/blocked-notifications.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-notifications.json")" -eq 0 ]]
rpc "$collaborator_token" list_social_notifications \
  '{"p_before_created_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/blocked-notification-page.json"
[[ "$(jq 'length' "$smoke_tmp/blocked-notification-page.json")" -eq 0 ]]
rpc "$collaborator_token" count_unread_social_notifications '{}' \
  "$smoke_tmp/blocked-unread-notification-count.json"
[[ "$(jq -er '.' "$smoke_tmp/blocked-unread-notification-count.json")" -eq 0 ]]
rpc "$collaborator_token" mark_social_notifications_read \
  "{\"p_notification_id\":\"$blocked_notification_id\"}" \
  "$smoke_tmp/blocked-notification-mark-read.json"
[[ "$(jq -er '.' "$smoke_tmp/blocked-notification-mark-read.json")" -eq 0 ]]
blocked_follow_status="$(rpc_status "$conductor_token" request_social_follow \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/blocked-follow.json")"
[[ "$blocked_follow_status" == "400" || "$blocked_follow_status" == "403" ]]
rpc "$collaborator_token" unblock_social_profile \
  "{\"p_profile_id\":\"$conductor_id\"}" \
  "$smoke_tmp/unblock.json"
[[ "$(jq -er '.' "$smoke_tmp/unblock.json")" == "true" ]]

stage="child social content unblock and reverse-direction block"
rest_get "$collaborator_token" \
  "social_notifications?select=id,read_at&id=eq.$blocked_notification_id" \
  "$smoke_tmp/unblocked-preserved-notification.json"
jq -e --arg notification "$blocked_notification_id" 'length == 1 and .[0].id == $notification and .[0].read_at == null' "$smoke_tmp/unblocked-preserved-notification.json" >/dev/null
rpc "$collaborator_token" count_unread_social_notifications '{}' \
  "$smoke_tmp/unblocked-unread-notification-count.json"
[[ "$(jq -er '.' "$smoke_tmp/unblocked-unread-notification-count.json")" -ge 1 ]]
rest_get "$collaborator_token" \
  "review_comments?select=id,author_id&review_id=eq.$review_id" \
  "$smoke_tmp/unblocked-review-comments.json"
jq -e --arg actor "$conductor_id" --arg owner "$collaborator_id" --arg blocked_comment "$blocked_author_comment_id" 'length == 2 and any(.[]; .id == $blocked_comment and .author_id == $actor) and any(.[]; .author_id == $owner)' "$smoke_tmp/unblocked-review-comments.json" >/dev/null
rest_get "$collaborator_token" \
  "review_reactions?select=profile_id,kind&review_id=eq.$review_id" \
  "$smoke_tmp/unblocked-review-reactions.json"
jq -e --arg actor "$conductor_id" 'length == 1 and .[0].profile_id == $actor and .[0].kind == "heart"' "$smoke_tmp/unblocked-review-reactions.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_broadcast_comments?select=id,author_id&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/unblocked-broadcast-comments.json"
jq -e --arg actor "$conductor_id" 'length == 1 and .[0].author_id == $actor' "$smoke_tmp/unblocked-broadcast-comments.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_broadcast_reactions?select=profile_id,kind&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/unblocked-broadcast-reactions.json"
jq -e --arg actor "$conductor_id" 'length == 1 and .[0].profile_id == $actor and .[0].kind == "headphones"' "$smoke_tmp/unblocked-broadcast-reactions.json" >/dev/null
rest_get "$collaborator_token" \
  "social_notifications?select=id,kind&actor_id=eq.$conductor_id&review_id=eq.$review_id" \
  "$smoke_tmp/unblocked-child-notifications.json"
[[ "$(jq 'length' "$smoke_tmp/unblocked-child-notifications.json")" -ge 2 ]]

rpc "$conductor_token" block_social_profile \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/reverse-block.json"
rest_get "$collaborator_token" \
  "review_comments?select=id,author_id&review_id=eq.$review_id" \
  "$smoke_tmp/reverse-blocked-review-comments.json"
jq -e --arg owner "$collaborator_id" 'length == 1 and .[0].author_id == $owner' "$smoke_tmp/reverse-blocked-review-comments.json" >/dev/null
rest_get "$collaborator_token" \
  "review_reactions?select=profile_id&review_id=eq.$review_id" \
  "$smoke_tmp/reverse-blocked-review-reactions.json"
[[ "$(jq 'length' "$smoke_tmp/reverse-blocked-review-reactions.json")" -eq 0 ]]
rpc "$collaborator_token" list_review_comments \
  "{\"p_review_id\":\"$review_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":50}" \
  "$smoke_tmp/reverse-blocked-review-comment-page.json"
jq -e --arg comment "$owner_comment_id" 'length == 1 and .[0].id == $comment' "$smoke_tmp/reverse-blocked-review-comment-page.json" >/dev/null
rpc "$collaborator_token" get_review_engagement \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/reverse-blocked-review-engagement.json"
jq -e '.heart_count == 1 and .comment_count == 2 and .viewer_has_hearted == false' "$smoke_tmp/reverse-blocked-review-engagement.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_broadcast_comments?select=id&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/reverse-blocked-broadcast-comments.json"
[[ "$(jq 'length' "$smoke_tmp/reverse-blocked-broadcast-comments.json")" -eq 0 ]]
rest_get "$collaborator_token" \
  "listening_broadcast_reactions?select=profile_id&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/reverse-blocked-broadcast-reactions.json"
[[ "$(jq 'length' "$smoke_tmp/reverse-blocked-broadcast-reactions.json")" -eq 0 ]]
rest_get "$collaborator_token" \
  "social_notifications?select=id&actor_id=eq.$conductor_id" \
  "$smoke_tmp/reverse-blocked-child-notifications.json"
[[ "$(jq 'length' "$smoke_tmp/reverse-blocked-child-notifications.json")" -eq 0 ]]
rpc "$collaborator_token" count_unread_social_notifications '{}' \
  "$smoke_tmp/reverse-blocked-unread-notification-count.json"
[[ "$(jq -er '.' "$smoke_tmp/reverse-blocked-unread-notification-count.json")" -eq 0 ]]
rpc "$conductor_token" unblock_social_profile \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/reverse-unblock.json"
[[ "$(jq -er '.' "$smoke_tmp/reverse-unblock.json")" == "true" ]]

stage="public profile records without a follow edge"
rpc "$collaborator_token" update_listening_diary_entry_with_rating \
  "{\"p_entry_id\":\"$history_entry_id\",\"p_played_at\":\"$history_played_at\",\"p_visibility\":\"public\",\"p_is_relisten\":true,\"p_tags\":[\"public\"],\"p_review_id\":\"$review_id\",\"p_rating\":2.5}" \
  "$smoke_tmp/public-profile-diary-update.json"
rpc "$conductor_token" list_profile_listening_diary \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_played_at\":null,\"p_before_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/public-profile-diary-stranger.json"
jq -e --arg entry "$history_entry_id" 'map(select(.id == $entry)) | length == 1 and .[0].review_id == null' "$smoke_tmp/public-profile-diary-stranger.json" >/dev/null
rpc "$collaborator_token" update_music_review \
  "{\"p_review_id\":\"$review_id\",\"p_rating\":4.5,\"p_body\":\"A public Harmony smoke review.\",\"p_visibility\":\"public\",\"p_contains_spoilers\":false,\"p_is_loved\":true}" \
  "$smoke_tmp/public-profile-review-update.json"
rpc "$conductor_token" list_profile_music_reviews \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_created_at\":null,\"p_before_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/public-profile-review-stranger.json"
jq -e --arg review "$review_id" 'map(select(.id == $review)) | length == 1' "$smoke_tmp/public-profile-review-stranger.json" >/dev/null
rpc "$conductor_token" list_profile_listening_diary \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_played_at\":null,\"p_before_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/public-profile-diary-visible-link.json"
jq -e --arg entry "$history_entry_id" --arg review "$review_id" 'map(select(.id == $entry)) | length == 1 and .[0].review_id == $review' "$smoke_tmp/public-profile-diary-visible-link.json" >/dev/null
rpc "$conductor_token" list_profile_loved_tracks \
  "{\"p_profile_id\":\"$collaborator_id\",\"p_before_updated_at\":null,\"p_before_canonical_track_id\":null,\"p_limit\":100}" \
  "$smoke_tmp/nonfollower-loved-shelf.json"
[[ "$(jq 'length' "$smoke_tmp/nonfollower-loved-shelf.json")" -eq 0 ]]

stage="review soft-delete detaches linked Diary"
foreign_atomic_delete_status="$(rpc_status "$conductor_token" delete_music_review \
  "{\"p_review_id\":\"$atomic_review_id\"}" \
  "$smoke_tmp/atomic-review-foreign-delete.json")"
[[ "$foreign_atomic_delete_status" == "200" ]]
[[ "$(jq -er '.' "$smoke_tmp/atomic-review-foreign-delete.json")" == "false" ]]
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$atomic_review_id\"}" \
  "$smoke_tmp/atomic-review-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/atomic-review-delete.json")" == "true" ]]
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$atomic_review_id\"}" \
  "$smoke_tmp/atomic-review-delete-repeat.json"
[[ "$(jq -er '.' "$smoke_tmp/atomic-review-delete-repeat.json")" == "false" ]]
rest_get "$collaborator_token" \
  "music_reviews?select=id&id=eq.$atomic_review_id" \
  "$smoke_tmp/atomic-review-after-delete.json"
[[ "$(jq 'length' "$smoke_tmp/atomic-review-after-delete.json")" -eq 0 ]]
rpc "$collaborator_token" list_my_listening_diary \
  '{"p_before_played_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/atomic-diary-after-review-delete.json"
jq -e --arg entry "$atomic_diary_id" --arg track "$cross_isrc_track_id" --arg played "$atomic_persisted_played_at" \
  'map(select(.id == $entry)) | length == 1 and .[0].canonical_tracks.id == $track and .[0].review_id == null and .[0].rating == 2.0 and .[0].visibility == "followers" and .[0].is_relisten == true and .[0].source == "manual" and .[0].tags == ["road trip","night"] and .[0].played_at == $played' \
  "$smoke_tmp/atomic-diary-after-review-delete.json" >/dev/null
rest_get "$collaborator_token" \
  "social_activity_events?select=id&review_id=eq.$atomic_review_id" \
  "$smoke_tmp/atomic-review-activity-after-delete.json"
[[ "$(jq 'length' "$smoke_tmp/atomic-review-activity-after-delete.json")" -eq 0 ]]
rpc "$collaborator_token" list_following_activity \
  '{"p_before_published_at":null,"p_before_id":null,"p_limit":100}' \
  "$smoke_tmp/linked-activity-after-review-delete.json"
jq -e --arg event "$atomic_diary_activity_id" 'map(select(.id == $event)) | length == 1 and .[0].kind == "diary_logged"' "$smoke_tmp/linked-activity-after-review-delete.json" >/dev/null

rest_patch "$collaborator_token" \
  "profile_social_settings?profile_id=eq.$collaborator_id" \
  '{"live_visibility":"private"}' \
  "$smoke_tmp/private-live-visibility-stop.json"
jq -e 'length == 1 and .[0].live_visibility == "private"' "$smoke_tmp/private-live-visibility-stop.json" >/dev/null
rest_get "$collaborator_token" \
  "listening_presence?select=profile_id&profile_id=eq.$collaborator_id" \
  "$smoke_tmp/private-live-visibility-presence.json"
[[ "$(jq 'length' "$smoke_tmp/private-live-visibility-presence.json")" -eq 0 ]]
rest_get "$collaborator_token" \
  "listening_broadcasts?select=id,ended_at,ended_reason&id=eq.$listening_broadcast_id" \
  "$smoke_tmp/stopped-eavesdrop-broadcast.json"
jq -e 'length == 1 and .[0].ended_at != null and (.[0].ended_reason == "stopped" or .[0].ended_reason == "expired")' "$smoke_tmp/stopped-eavesdrop-broadcast.json" >/dev/null
rpc "$collaborator_token" list_eavesdrop_broadcasts \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"apple_music\",\"p_storefront\":\"us\"}" \
  "$smoke_tmp/stopped-notification-broadcast-target.json"
[[ "$(jq 'length' "$smoke_tmp/stopped-notification-broadcast-target.json")" -eq 0 ]]
rpc "$collaborator_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/stopped-notification-broadcast-snapshot-owner.json"
jq -e --arg broadcast "$listening_broadcast_id" --arg track "$cross_isrc_track_id" '
  length == 1 and .[0].broadcast_id == $broadcast
  and ((.[0].ended_reason == "stopped" and .[0].status == "ended")
    or (.[0].ended_reason == "expired" and .[0].status == "expired"))
  and .[0].canonical_track_id == $track
  and .[0].track_title == "Cross Provider Recording"
  and .[0].ended_at != null and .[0].effective_ended_at == .[0].ended_at
  and .[0].source_provider == "apple_music"
  and .[0].source_provider_track_id == "harmony-cross-isrc-apple"
  and .[0].viewer_provider == "spotify"
  and (.[] | .viewer_provider_track_id | length) > 0
' "$smoke_tmp/stopped-notification-broadcast-snapshot-owner.json" >/dev/null
rpc "$conductor_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/stopped-notification-broadcast-snapshot-viewer.json"
[[ "$(jq 'length' "$smoke_tmp/stopped-notification-broadcast-snapshot-viewer.json")" -eq 0 ]]
rest_get "$conductor_token" \
  "listening_broadcast_comments?select=id&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/stopped-eavesdrop-comments-viewer.json"
[[ "$(jq 'length' "$smoke_tmp/stopped-eavesdrop-comments-viewer.json")" -eq 0 ]]
rest_get "$collaborator_token" \
  "listening_broadcast_comments?select=id,author_id,body&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/stopped-eavesdrop-comments-owner.json"
jq -e --arg comment "$listening_comment_id" --arg author "$conductor_id" '
  length == 1 and .[0].id == $comment and .[0].author_id == $author
  and .[0].body == "This transition is perfect."
' "$smoke_tmp/stopped-eavesdrop-comments-owner.json" >/dev/null
rest_get "$conductor_token" \
  "listening_broadcast_reactions?select=profile_id,kind&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/stopped-eavesdrop-reactions-viewer.json"
[[ "$(jq 'length' "$smoke_tmp/stopped-eavesdrop-reactions-viewer.json")" -eq 0 ]]
rest_get "$collaborator_token" \
  "listening_broadcast_reactions?select=profile_id,kind&broadcast_id=eq.$listening_broadcast_id" \
  "$smoke_tmp/stopped-eavesdrop-reactions-owner.json"
jq -e --arg actor "$conductor_id" '
  length == 1 and .[0].profile_id == $actor and .[0].kind == "headphones"
' "$smoke_tmp/stopped-eavesdrop-reactions-owner.json" >/dev/null
rpc "$collaborator_token" stop_listening_presence '{}' \
  "$smoke_tmp/stopped-eavesdrop-idempotent.json"
[[ "$(jq -er '.' "$smoke_tmp/stopped-eavesdrop-idempotent.json")" == "true" ]]
stopped_eavesdrop_comment_status="$(rpc_status "$conductor_token" add_listening_broadcast_comment \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_body\":\"Too late.\"}" \
  "$smoke_tmp/stopped-eavesdrop-comment.json")"
[[ "$stopped_eavesdrop_comment_status" == "400" || "$stopped_eavesdrop_comment_status" == "403" ]]

stage="settings-driven live consent stop"
settings_stop_expires_at="$(date -u -v+5M '+%Y-%m-%dT%H:%M:%SZ')"
rpc "$conductor_token" publish_listening_presence \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_provider\":\"spotify\",\"p_provider_track_id\":\"spotify:track:harmony-cross-isrc\",\"p_provider_deep_link\":\"https://open.spotify.com/track/harmony-cross-isrc\",\"p_status\":\"listening\",\"p_visibility\":\"private\",\"p_started_at\":\"$(date -u -v-2M '+%Y-%m-%dT%H:%M:%SZ')\",\"p_expires_at\":\"$settings_stop_expires_at\"}" \
  "$smoke_tmp/settings-stop-presence.json"
settings_stop_broadcast_id="$(jq -er 'if type == "array" then .[0].broadcast_id else .broadcast_id end' "$smoke_tmp/settings-stop-presence.json")"
rest_patch "$conductor_token" \
  "profile_social_settings?profile_id=eq.$conductor_id" \
  '{"live_visibility":"private"}' \
  "$smoke_tmp/settings-stop-private.json"
rest_get "$conductor_token" \
  "listening_presence?select=profile_id&profile_id=eq.$conductor_id" \
  "$smoke_tmp/settings-stop-removed-presence.json"
[[ "$(jq 'length' "$smoke_tmp/settings-stop-removed-presence.json")" -eq 0 ]]
rpc "$conductor_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$settings_stop_broadcast_id\",\"p_viewer_provider\":\"apple_music\",\"p_storefront\":\"us\"}" \
  "$smoke_tmp/settings-stop-snapshot.json"
jq -e --arg broadcast "$settings_stop_broadcast_id" '
  length == 1 and .[0].broadcast_id == $broadcast
  and .[0].status == "ended" and .[0].ended_reason == "stopped"
  and .[0].ended_at != null and .[0].effective_ended_at == .[0].ended_at
' "$smoke_tmp/settings-stop-snapshot.json" >/dev/null

stage="materialized expired eavesdrop snapshot"
expiry_presence_expires_at="$(date -u -v+6S '+%Y-%m-%dT%H:%M:%SZ')"
rpc "$collaborator_token" publish_listening_presence \
  "{\"p_canonical_track_id\":\"$cross_isrc_track_id\",\"p_provider\":\"apple_music\",\"p_provider_track_id\":\"harmony-cross-isrc-apple\",\"p_provider_deep_link\":\"https://music.apple.com/us/song/harmony-cross-isrc/90101\",\"p_status\":\"paused\",\"p_visibility\":\"private\",\"p_started_at\":\"$(date -u -v-2M '+%Y-%m-%dT%H:%M:%SZ')\",\"p_expires_at\":\"$expiry_presence_expires_at\"}" \
  "$smoke_tmp/expiring-eavesdrop-presence.json"
expired_listening_broadcast_id="$(jq -er 'if type == "array" then .[0].broadcast_id else .broadcast_id end' "$smoke_tmp/expiring-eavesdrop-presence.json")"
sleep 7
rpc "$collaborator_token" stop_listening_presence '{}' \
  "$smoke_tmp/materialize-expired-eavesdrop.json"
rpc "$collaborator_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$expired_listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/expired-eavesdrop-snapshot-owner.json"
jq -e --arg broadcast "$expired_listening_broadcast_id" '
  length == 1 and .[0].broadcast_id == $broadcast
  and .[0].status == "expired" and .[0].ended_reason == "expired"
  and .[0].ended_at == .[0].expires_at
  and .[0].effective_ended_at == .[0].expires_at
  and .[0].track_title == "Cross Provider Recording"
  and .[0].source_provider == "apple_music"
  and .[0].viewer_provider == "spotify"
' "$smoke_tmp/expired-eavesdrop-snapshot-owner.json" >/dev/null
rpc "$collaborator_token" list_eavesdrop_broadcasts \
  "{\"p_broadcast_id\":\"$expired_listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/expired-eavesdrop-active-feed.json"
[[ "$(jq 'length' "$smoke_tmp/expired-eavesdrop-active-feed.json")" -eq 0 ]]
rpc "$collaborator_token" delete_music_list \
  "{\"p_list_id\":\"$music_list_id\"}" \
  "$smoke_tmp/music-list-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/music-list-delete.json")" == "true" ]]
rest_get "$collaborator_token" \
  "music_lists?select=id&id=eq.$music_list_id&limit=1" \
  "$smoke_tmp/deleted-music-list.json"
[[ "$(jq 'length' "$smoke_tmp/deleted-music-list.json")" -eq 0 ]]
rpc "$conductor_token" request_social_follow \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/refollow.json"
rpc "$conductor_token" remove_social_follow \
  "{\"p_profile_id\":\"$collaborator_id\"}" \
  "$smoke_tmp/unfollow.json"
[[ "$(jq -er '.' "$smoke_tmp/unfollow.json")" == "true" ]]
rpc "$collaborator_token" delete_listening_history_entry \
  "{\"p_entry_id\":\"$history_entry_id\"}" \
  "$smoke_tmp/history-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/history-delete.json")" == "true" ]]
rest_get "$collaborator_token" \
  "listening_history_entries?select=id&id=eq.$history_entry_id" \
  "$smoke_tmp/deleted-history.json"
[[ "$(jq 'length' "$smoke_tmp/deleted-history.json")" -eq 0 ]]
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$review_id\"}" \
  "$smoke_tmp/review-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/review-delete.json")" == "true" ]]
rest_get "$collaborator_token" \
  "music_reviews?select=id&id=eq.$review_id&limit=1" \
  "$smoke_tmp/deleted-review.json"
[[ "$(jq 'length' "$smoke_tmp/deleted-review.json")" -eq 0 ]]
rpc "$collaborator_token" delete_music_review \
  "{\"p_review_id\":\"$album_review_id\"}" \
  "$smoke_tmp/album-review-delete.json"
[[ "$(jq -er '.' "$smoke_tmp/album-review-delete.json")" == "true" ]]

stage="expired session rejection"
expired_invite_code="EXP$(printf '%05d' "$((RANDOM % 100000))")"
expired_at="$(date -u -v-1H '+%Y-%m-%dT%H:%M:%SZ')"
rpc "$conductor_token" create_session \
  "{\"p_title\":\"Expired Harmony smoke\",\"p_invite_code\":\"$expired_invite_code\",\"p_playback_mode\":\"queue_only\",\"p_allow_collaborator_invites\":false,\"p_expires_at\":\"$expired_at\",\"p_allow_collaborator_reordering\":false}" \
  "$smoke_tmp/expired-session.json"
jq -e '(if type == "array" then .[0] else . end) | .allow_collaborator_reordering == false' "$smoke_tmp/expired-session.json" >/dev/null
expired_join_status="$(rpc_status "$collaborator_token" join_session_by_invite \
  "{\"p_invite_code\":\"$expired_invite_code\"}" \
  "$smoke_tmp/expired-join.json")"
[[ "$expired_join_status" == "400" || "$expired_join_status" == "404" ]]

rest_get "$collaborator_token" \
  "session_members?select=profile_id,role&session_id=eq.$session_id" \
  "$smoke_tmp/members.json"
[[ "$(jq 'length' "$smoke_tmp/members.json")" -eq 2 ]]
jq -e --arg actor "$conductor_id" '.[] | select(.profile_id == $actor and .role == "conductor")' "$smoke_tmp/members.json" >/dev/null
jq -e --arg actor "$collaborator_id" '.[] | select(.profile_id == $actor and .role == "collaborator")' "$smoke_tmp/members.json" >/dev/null

stage="invite permission enforcement"
collaborator_invite_permission_status="$(rpc_status "$collaborator_token" set_harmony_collaborator_invites \
  "{\"p_session_id\":\"$session_id\",\"p_allow_collaborator_invites\":false}" \
  "$smoke_tmp/collaborator-invite-permission.json")"
[[ "$collaborator_invite_permission_status" == "400" || "$collaborator_invite_permission_status" == "403" ]]
rpc "$conductor_token" set_harmony_collaborator_invites \
  "{\"p_session_id\":\"$session_id\",\"p_allow_collaborator_invites\":false}" \
  "$smoke_tmp/conductor-invite-permission.json"
jq -e 'if type == "array" then .[0].allow_collaborator_invites == false else .allow_collaborator_invites == false end' "$smoke_tmp/conductor-invite-permission.json" >/dev/null

stage="catalog lookup"
rest_get "$conductor_token" \
  'canonical_tracks?select=id&order=created_at.asc&limit=2' \
  "$smoke_tmp/tracks.json"
[[ "$(jq 'length' "$smoke_tmp/tracks.json")" -eq 2 ]]
track_one="$(jq -er '.[0].id' "$smoke_tmp/tracks.json")"
track_two="$(jq -er '.[1].id' "$smoke_tmp/tracks.json")"

stage="Conductor add and idempotent replay"
conductor_add_command="$(new_uuid)"
rpc "$conductor_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$conductor_add_command\",\"p_expected_revision\":0,\"p_type\":\"add\",\"p_payload\":{\"canonical_track_id\":\"$track_one\"}}" \
  "$smoke_tmp/conductor-add.json"
conductor_added_item_id="$(jq -er '.queue_item_id' "$smoke_tmp/conductor-add.json")"
jq -e '.status == "applied" and .idempotent == false and .revision == 1 and (.queue_item_id | length) > 0' "$smoke_tmp/conductor-add.json" >/dev/null

rpc "$conductor_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$conductor_add_command\",\"p_expected_revision\":0,\"p_type\":\"add\",\"p_payload\":{\"canonical_track_id\":\"$track_one\"}}" \
  "$smoke_tmp/conductor-add-replay.json"
jq -e --arg item "$conductor_added_item_id" '.status == "applied" and .idempotent == true and .revision == 1 and .queue_item_id == $item' "$smoke_tmp/conductor-add-replay.json" >/dev/null
rest_get "$conductor_token" \
  "queue_events?select=payload&session_id=eq.$session_id&command_id=eq.$conductor_add_command" \
  "$smoke_tmp/conductor-add-event.json"
jq -e --arg item "$conductor_added_item_id" 'length == 1 and .[0].payload.queue_item_id == $item' "$smoke_tmp/conductor-add-event.json" >/dev/null

stage="collaborator add"
collaborator_add_command="$(new_uuid)"
rpc "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$collaborator_add_command\",\"p_expected_revision\":1,\"p_type\":\"add\",\"p_payload\":{\"canonical_track_id\":\"$track_two\"}}" \
  "$smoke_tmp/collaborator-add.json"
collaborator_added_item_id="$(jq -er '.queue_item_id' "$smoke_tmp/collaborator-add.json")"
jq -e '.status == "applied" and .revision == 2 and (.queue_item_id | length) > 0' "$smoke_tmp/collaborator-add.json" >/dev/null

stage="queue ownership lookup"
rest_get "$conductor_token" \
  "queue_items?select=id,added_by,position&session_id=eq.$session_id&order=position.asc" \
  "$smoke_tmp/queue.json"
[[ "$(jq 'length' "$smoke_tmp/queue.json")" -eq 2 ]]
conductor_item_id="$(jq -er --arg actor "$conductor_id" '.[] | select(.added_by == $actor) | .id' "$smoke_tmp/queue.json")"
collaborator_item_id="$(jq -er --arg actor "$collaborator_id" '.[] | select(.added_by == $actor) | .id' "$smoke_tmp/queue.json")"
[[ "$conductor_item_id" == "$conductor_added_item_id" ]]
[[ "$collaborator_item_id" == "$collaborator_added_item_id" ]]

stage="default collaborator reorder permission"
rpc "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":2,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$collaborator_item_id\",\"position\":512}}" \
  "$smoke_tmp/default-collaborator-move.json"
jq -e '.status == "applied" and .revision == 3' "$smoke_tmp/default-collaborator-move.json" >/dev/null

stage="collaborator reordering setting authority"
collaborator_reordering_permission_status="$(rpc_status "$collaborator_token" set_harmony_collaborator_reordering \
  "{\"p_session_id\":\"$session_id\",\"p_allow_collaborator_reordering\":false}" \
  "$smoke_tmp/collaborator-reordering-permission.json")"
[[ "$collaborator_reordering_permission_status" == "400" || "$collaborator_reordering_permission_status" == "403" ]]
rpc "$conductor_token" set_harmony_collaborator_reordering \
  "{\"p_session_id\":\"$session_id\",\"p_allow_collaborator_reordering\":false}" \
  "$smoke_tmp/conductor-disable-reordering.json"
jq -e '(if type == "array" then .[0] else . end) | .allow_collaborator_reordering == false and .queue_revision == 3' "$smoke_tmp/conductor-disable-reordering.json" >/dev/null
rest_get "$collaborator_token" \
  "sessions?select=id,allow_collaborator_reordering,queue_revision&id=eq.$session_id" \
  "$smoke_tmp/disabled-reordering-projection.json"
jq -e 'length == 1 and .[0].allow_collaborator_reordering == false and .[0].queue_revision == 3' "$smoke_tmp/disabled-reordering-projection.json" >/dev/null

collaborator_move_status="$(rpc_status "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":3,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$collaborator_item_id\",\"position\":640}}" \
  "$smoke_tmp/disabled-collaborator-move.json")"
[[ "$collaborator_move_status" == "400" || "$collaborator_move_status" == "403" ]]

stage="collaborator stale revision and nonmember rejection"
rpc "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":2,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$collaborator_item_id\",\"position\":640}}" \
  "$smoke_tmp/stale-collaborator-move.json"
jq -e '.status == "conflict" and .revision == 3' "$smoke_tmp/stale-collaborator-move.json" >/dev/null
nonmember_move_status="$(rpc_status "$directory_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":3,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$collaborator_item_id\",\"position\":640}}" \
  "$smoke_tmp/nonmember-move.json")"
[[ "$nonmember_move_status" == "400" || "$nonmember_move_status" == "403" ]]

collaborator_remove_other_status="$(rpc_status "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":3,\"p_type\":\"remove\",\"p_payload\":{\"queue_item_id\":\"$conductor_item_id\"}}" \
  "$smoke_tmp/collaborator-remove-other.json")"
[[ "$collaborator_remove_other_status" == "400" || "$collaborator_remove_other_status" == "403" ]]

stage="non-finite queue position rejection"
nan_move_status="$(rpc_status "$conductor_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":3,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$collaborator_item_id\",\"position\":\"NaN\"}}" \
  "$smoke_tmp/nan-move.json")"
[[ "$nan_move_status" == "400" ]]
infinity_move_status="$(rpc_status "$conductor_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":3,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$collaborator_item_id\",\"position\":\"Infinity\"}}" \
  "$smoke_tmp/infinity-move.json")"
[[ "$infinity_move_status" == "400" ]]

stage="Conductor reorder while collaborators are disabled"
rpc "$conductor_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":3,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$collaborator_item_id\",\"position\":256}}" \
  "$smoke_tmp/conductor-move.json"
jq -e '.status == "applied" and .revision == 4' "$smoke_tmp/conductor-move.json" >/dev/null

stage="Conductor enables collaborator reordering"
rpc "$conductor_token" set_harmony_collaborator_reordering \
  "{\"p_session_id\":\"$session_id\",\"p_allow_collaborator_reordering\":true}" \
  "$smoke_tmp/conductor-enable-reordering.json"
jq -e '(if type == "array" then .[0] else . end) | .allow_collaborator_reordering == true and .queue_revision == 4' "$smoke_tmp/conductor-enable-reordering.json" >/dev/null
rpc "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":4,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$conductor_item_id\",\"position\":768}}" \
  "$smoke_tmp/enabled-collaborator-move.json"
jq -e '.status == "applied" and .revision == 5' "$smoke_tmp/enabled-collaborator-move.json" >/dev/null

stage="collaborator removes own item"
rpc "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":5,\"p_type\":\"remove\",\"p_payload\":{\"queue_item_id\":\"$collaborator_item_id\"}}" \
  "$smoke_tmp/collaborator-remove-own.json"
jq -e '.status == "applied" and .revision == 6' "$smoke_tmp/collaborator-remove-own.json" >/dev/null

stage="collaborator playback rejection"
collaborator_play_status="$(rpc_status "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":6,\"p_type\":\"play\",\"p_payload\":{\"status\":\"playing\"}}" \
  "$smoke_tmp/collaborator-play.json")"
[[ "$collaborator_play_status" == "400" || "$collaborator_play_status" == "403" ]]

stage="queue-only playback rejection"
conductor_play_status="$(rpc_status "$conductor_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":6,\"p_type\":\"play\",\"p_payload\":{\"status\":\"playing\"}}" \
  "$smoke_tmp/conductor-play.json")"
[[ "$conductor_play_status" == "400" || "$conductor_play_status" == "403" ]]

stage="collaborator end rejection"
collaborator_end_status="$(curl --silent --show-error \
  -X POST "$supabase_url/rest/v1/rpc/end_harmony_session" \
  -H "apikey: $publishable_key" \
  -H "Authorization: Bearer $collaborator_token" \
  -H "Content-Type: application/json" \
  --data "{\"p_session_id\":\"$session_id\"}" \
  -o "$smoke_tmp/collaborator-end.json" \
  -w '%{http_code}')"
[[ "$collaborator_end_status" == "400" || "$collaborator_end_status" == "403" ]]

stage="Conductor end and cleanup"
rpc "$conductor_token" end_harmony_session \
  "{\"p_session_id\":\"$session_id\"}" \
  "$smoke_tmp/end.json"

ended_reordering_setting_status="$(rpc_status "$conductor_token" set_harmony_collaborator_reordering \
  "{\"p_session_id\":\"$session_id\",\"p_allow_collaborator_reordering\":false}" \
  "$smoke_tmp/ended-reordering-setting.json")"
[[ "$ended_reordering_setting_status" == "400" || "$ended_reordering_setting_status" == "404" ]]
ended_move_status="$(rpc_status "$collaborator_token" apply_queue_command \
  "{\"p_session_id\":\"$session_id\",\"p_command_id\":\"$(new_uuid)\",\"p_expected_revision\":6,\"p_type\":\"move\",\"p_payload\":{\"queue_item_id\":\"$conductor_item_id\",\"position\":384}}" \
  "$smoke_tmp/ended-collaborator-move.json")"
[[ "$ended_move_status" == "400" || "$ended_move_status" == "404" ]]

cleanup_account "$collaborator_token"
collaborator_token=""
rest_get "$conductor_token" \
  "profiles?select=id&id=eq.$collaborator_id" \
  "$smoke_tmp/deleted-collaborator-profile.json"
[[ "$(jq 'length' "$smoke_tmp/deleted-collaborator-profile.json")" -eq 0 ]]
rpc "$conductor_token" get_listening_broadcast_snapshot \
  "{\"p_broadcast_id\":\"$listening_broadcast_id\",\"p_viewer_provider\":\"spotify\",\"p_storefront\":\"global\"}" \
  "$smoke_tmp/deleted-account-eavesdrop-snapshot.json"
[[ "$(jq 'length' "$smoke_tmp/deleted-account-eavesdrop-snapshot.json")" -eq 0 ]]
cleanup_account "$directory_token"
directory_token=""
cleanup_account "$conductor_token"
conductor_token=""

printf 'Harmony live smoke passed: auth, session permissions, collaboration roles, queue ownership, conflicts, idempotency, Realtime, end, cleanup\n'
