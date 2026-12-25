#!/usr/bin/env bash
printf '\0prompt\x1f\n'

if (($#)); then
  # Focus order can change while the picker is open.
  [[ ${ROFI_INFO-} =~ ^0x[[:xdigit:]]+$ ]] || exit 0
  hyprctl dispatch "hl.dsp.focus({ window = \"address:$ROFI_INFO\" })" >/dev/null
  exit
fi

IFS=: read -ra dirs <<<"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
dirs=("${XDG_DATA_HOME:-$HOME/.local/share}" "${dirs[@]}")
declare -A names icons

# Read desktop entries once per class. Treat window and desktop text as data.
hyprctl clients -j | jq --raw-output0 '
  def clean: gsub("[[:cntrl:]]"; " ");
  sort_by(.focusHistoryID)[] | .address, (.class | clean), (.title | clean | sub("_/$"; ""))
' | while IFS= read -rd '' addr && IFS= read -rd '' class && IFS= read -rd '' title; do
  key=${class:-$title}
  key=${key:-unknown}
  if [[ ! -v names[$key] ]]; then
    names[$key]=$key
    icons[$key]=$key
    desktop=$key
    [[ $desktop == bluebubbles ]] && desktop=app.bluebubbles.BlueBubbles
    if [[ $desktop != */* ]]; then
      for dir in "${dirs[@]}"; do
        [[ -n $dir ]] || continue
        entry="$dir/applications/$desktop.desktop"
        [[ -f $entry ]] || entry="$dir/applications/${desktop,,}.desktop"
        [[ -r $entry && -f $entry ]] || continue
        while IFS='=' read -r field value; do
          case $field in
          Name) names[$key]=$value ;;
          Icon) icons[$key]=$value ;;
          '[Desktop Action '*) break ;;
          esac
        done <"$entry"
        break
      done
    fi
  fi
  printf '%s\t%s\0icon\x1f%s\x1fmeta\x1f%s\x1finfo\x1f%s\n' \
    "${names[$key]}" "$title" "${icons[$key]}" "$class" "$addr"
done
