#!/usr/bin/env bash
if pid=$(pgrep -n -u "$UID" -x rofi); then
  kill "$pid"
elif (($#)); then
  exec rofi "$@"
fi
