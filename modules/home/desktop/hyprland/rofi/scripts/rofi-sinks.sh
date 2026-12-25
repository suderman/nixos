#!/usr/bin/env bash
printf '\0prompt\x1f\n'

bluez='^bluez_output\.(([[:xdigit:]]{2}_){5}[[:xdigit:]]{2})\.'
if (($#)); then
  sink=${ROFI_INFO-}
  [[ -n $sink ]] || exit 0
  if [[ $sink =~ $bluez ]]; then
    addr=${BASH_REMATCH[1]//_/:}
    if bluetoothctl info "$addr" >/dev/null 2>&1; then
      bluetoothctl unblock "$addr" >/dev/null 2>&1 || true
      # Retry once on timeout. A connected sink may already be usable.
      bluetoothctl connect "$addr" >/dev/null 2>&1 || bluetoothctl connect "$addr" >/dev/null 2>&1 || true
    fi
  fi

  if pactl set-default-sink "$sink" 2>/dev/null; then
    # Streams can disappear between listing and moving them.
    pactl list short sink-inputs | while read -r id _; do
      pactl move-sink-input "$id" "$sink" || true
    done
    hyprctl notify 1 3000 0 "  $1" >/dev/null
  else
    hyprctl notify 3 3000 0 "  $1" >/dev/null
  fi
  exit
fi

pulse="${XDG_CONFIG_HOME:-$HOME/.config}/pulse"
default=$(pactl get-default-sink || true)
declare -A skip=()
mapfile -t hidden <"$pulse/hidden-sinks"
for sink in "${hidden[@]}"; do
  [[ -z $sink ]] || skip[$sink]=1
done

# One row per sink, including virtual outputs with no physical ports.
sinks=$(pactl -f json list sinks)
while IFS= read -rd '' sink && IFS= read -rd '' label; do
  [[ -v skip[$sink] ]] && continue
  skip[$sink]=1
  icon=audio-ready
  [[ $sink == "$default" ]] && icon=audio-on
  printf '%s\0icon\x1f%s\x1finfo\x1f%s\n' "$label" "$icon" "$sink"
done < <(jq --raw-output0 '
  .[] | (.ports // []) as $ports |
  [$ports[] | select(.availability != "not available") | .description] as $active |
  select($ports == [] or $active != []) |
  .name, ([$active | join(" / ") | select(length > 0)] + [.properties."device.description" // .description // .name] | join("\t") | gsub("[\r\n]"; " "))
' <<<"$sinks")

# Saved Bluetooth outputs remain selectable when disconnected.
mapfile -t extra <"$pulse/extra-sinks"
if ((${#extra[@]})); then
  devices=$(bluetoothctl devices 2>/dev/null || true)
fi
for sink in "${extra[@]}"; do
  [[ -z $sink || -v skip[$sink] ]] && continue
  skip[$sink]=1
  label=${sink#*_output.}
  label=${label//_/ }
  if [[ $sink =~ $bluez ]]; then
    addr=${BASH_REMATCH[1]//_/:}
    label=$addr
    while read -r _ mac name; do
      [[ $mac != "$addr" ]] || label=$name
    done <<<"$devices"
  fi
  printf '%s\0icon\x1faudio-off\x1finfo\x1f%s\n' "$label" "$sink"
done
