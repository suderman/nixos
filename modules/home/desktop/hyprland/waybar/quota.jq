# Average each quota window independently; absent windows do not contribute.
def percent: if . == null then "n/a" else (round | tostring) + "%" end;
def age_text:
  if . == null then "never" else
    ([0, (now - .)] | max | floor) as $s |
    if $s < 60 then "just now" elif $s < 3600 then "\($s / 60 | floor)m ago" else "\($s / 3600 | floor)h ago" end
  end;
def duration:
  ([0, .] | max | floor) as $s |
  if $s >= 86400 then "\($s / 86400 | floor)d \($s % 86400 / 3600 | floor)h"
  elif $s >= 3600 then "\($s / 3600 | floor)h \($s % 3600 / 60 | floor)m"
  else "\($s / 60 | floor)m" end;
def metric:
  . + {
    percentText: (.remaining | percent),
    resetText: (if .resetAt == null then "reset unknown" elif .resetAt <= now then "reset due" else "reset in " + (.resetAt - now | duration) end),
    resetAtText: (if .resetAt == null then "" else .resetAt | localtime | strftime("%a %-I:%M%P") end),
    paceMarker: (if .resetAt == null or (.seconds // 0) <= 0 then null else [0, ([100, ((.resetAt - now) / .seconds * 100)] | min)] | max end)
  };
# June's daemon reads quota every five minutes and serves reads up to five minutes old, so a healthy reading is often
# six or seven minutes old; stale means about two missed refreshes, not one ordinary cycle.
# Weekly above 5 hour within each group, the groups kept in the order the provider gave them.
def window_order: if (.name | test("weekly$"; "i")) then 0 elif (.name | test("5 hour$")) then 1 else 2 end;
def ordered($w): [$w[].group] as $groups | $w | to_entries | sort_by((.value.group as $g | $groups | index($g)), (.value | window_order), .key) | map(.value);
def stale_after: 900;
# A Claude one-year token's quota comes from a probe June runs at most every fifteen minutes, so a healthy reading is up
# to about thirty minutes old; as in June's PROBE_FRESH_S, stale means about two missed probes.
def probe_stale_after: 2700;
def account:
  . + {
    stale: ((.error // "") != "" or (.fetched // 0) < now - (if .probe then probe_stale_after else stale_after end)),
    updatedText: (.fetched | age_text),
    windows: ordered([.windows[] | metric]),
    # Free limit resets Codex and Claude accounts hold, which June only shows. They can be weeks off, so name the day.
    resetsText: (if (.resets.available // 0) == 0 then "" else
      "\(.resets.available) free limit reset\(if .resets.available == 1 then "" else "s" end)" +
      (if .resets.expiresAt == null then "" else " · use by " + (.resets.expiresAt | localtime | strftime("%a %b %-d, %-I:%M%P")) end) end),
    score: (if .provider == "antigravity" then
      ([.windows | group_by(.group)[] | map(.remaining) | min] | max // -1)
    else
      ([.windows[] | select(.name == "5 hour" or .name == "Weekly") | .remaining] | min // -1)
    end)
  } |
  .status = (if .disabled then "Paused" elif .unavailable then "Unavailable" elif .stale then "Stale" elif (.windows | length) == 0 then "Unknown" else "Ready" end);
def window_average($name; $label):
  [.[] | select(.disabled == false and .stale == false) | .windows[] | select(.name == $name) | .remaining] |
  select(length > 0) |
  {name: $name, label: $label, remaining: (add / length), count: length};
def provider($id; $title; $icon):
  [.accounts[] | select(.provider == $id) | account] as $accounts |
  (if $id == "antigravity" then [] else
    $accounts | [window_average("5 hour"; "5h"), window_average("Weekly"; "wk")]
  end) as $windows |
  {
    id: $id, title: $title, icon: $icon,
    accounts: ($accounts | sort_by(.disabled, -.score, .label)),
    ready: ([$accounts[] | select(.status == "Ready" and .score > 0)] | length),
    count: ($accounts | length),
    windows: $windows,
    short: (if ($windows | length) == 0 then "unknown" else
      [$windows[] | "\(.label) \(.remaining | percent)"] | join(" · ") end)
  };
{
  providers: [
    provider("codex"; "Codex"; "󰊚"),
    provider("claude"; "Claude"; "✻"),
    (if $mode != "bar" then provider("antigravity"; "Antigravity"; "") | select(.count > 0) else empty end)
  ],
  # The oldest reading's own age: this output is made now, whatever the readings' ages.
  updatedText: ([.accounts[].fetched | select(. != null)] | min | age_text),
  message: (if $failure != "" then $failure elif (.error // "") != "" then .error elif .fetched == null then "Waiting for first quota snapshot." elif .fetched < now - stale_after then "Quota is stale. Run june quota to see why." else "" end)
} |
.class = (if .message != "" or any(.providers[].accounts[]; .stale) then "stale"
  elif all(.providers[] | select(.count > 0); .ready == 0) then "critical" else "ok" end) |
if $mode == "bar" then {
  text: ([.providers[] | select(.count > 0) | "\(.icon) \(.short)"] | if length == 0 then "󰊚 quota" else join("  ") end) + (if .class == "stale" then " !" else "" end),
  class,
  tooltip: ([
    "Subscription quota from june quota. Equal-account averages per window, not pooled capacity. Stale data excluded.",
    (.providers[] | select(.count > 0) | . as $provider |
      "\(.title): \(.ready)/\(.count) accounts with allowance" +
      (if (.windows | length) == 0 then "\nNo fresh quota data" else
        ([.windows[] | "\(.name): \(.remaining | percent) mean remaining (\(.count)/\($provider.count) accounts)"] | "\n" + join("\n")) end)),
    (if .message != "" then .message else empty end),
    "Click for accounts."
  ] | join("\n\n"))
} else . end
