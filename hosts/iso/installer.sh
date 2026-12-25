#!/usr/bin/env bash
set -euo pipefail

# Ensure root
if [[ "$(id -u)" != "0" ]]; then
  echo "Must run this script as root"
  exit 1
fi

main() {

  # Get hostname (or create new one)
  local hostname
  hostname="$(get_hostname)"
  if [[ -z $hostname ]]; then
    echo "No host selected"
    exit 1
  fi

  local hostdir="/etc/nixos/hosts/$hostname"
  local hostcfg="$hostdir/configuration.nix"
  local diskcfg="$hostdir/disk-configuration.nix"
  local hardcfg="$hostdir/hardware-configuration.nix"
  local storage="/mnt/main/storage"

  # Generate hardware config or use template
  if gum confirm "Detect hardware on this host?" \
    --affirmative="Yes, replace hardware-configuration.nix" \
    --negative="No" --default="No"; then
    nix run /etc/nixos detect hardware "$hardcfg"
  fi

  # Optionally include detected disk info in template
  if gum confirm "Detect disks on this host?" \
    --affirmative="Yes, replace disk-configuration.nix" \
    --negative="No" --default="No"; then
    nix run /etc/nixos detect disks "$diskcfg"
  fi

  # Edit configuration files in neovim
  if gum confirm "Edit host configuration files?" \
    --affirmative="Yes, make edits" \
    --negative="No" --default="No"; then
    nvim "$diskcfg" "$hostcfg" "$hardcfg" || true
  fi

  # Destroy, format, and mount disks
  set_disks "$diskcfg"

  # Receive the host age identity
  set_hostkey "$hostdir" "/mnt/$storage"

  # Persist hostname and save copy of repo
  mkdir -p "/mnt/$storage/etc"
  echo "$hostname" >/mnt/$storage/etc/hostname
  rsync -a --delete --chown=1000:100 /etc/nixos/ /mnt/$storage/etc/nixos/

  # Install nixos
  if gum confirm "Install NixOS?" --affirmative="Do it" --negative="No way"; then
    nixos-install --flake "/etc/nixos/#$hostname" --no-root-passwd --root /mnt
    echo
    gum style \
      --border="rounded" \
      --border-foreground="29" \
      --foreground="82" \
      --padding="0 1" \
      "❄ Power down, remove ISO, and boot up."
  fi

}

# Choose host from flake
get_hostname() {
  # shellcheck disable=SC2012
  ls -1 hosts/*/disk-configuration.nix | cut -d'/' -f2 | gum choose
}

# Select disks to destroy and format
get_disks() {
  nix eval --extra-experimental-features pipe-operators --impure --expr \
    "(import $1 {}).disko.devices.disk |> 
      builtins.mapAttrs (name: disk: name + disk.device) |> 
      builtins.attrValues |> 
      toString" | xargs |
    tr ' ' '\n' |
    sed -E 's|^ssd|0ssd|g' | sort | sed -E 's|^0ssd|ssd|g' |
    sed -E 's|/dev/disk/by-id/| |g' |
    gum choose --no-limit --header "Choose disks to destroy & format:" |
    awk 'BEGIN { printf "[" }
       NF { printf (n++ ? " \"%s\"" : "\"%s\"", $1) }
       END { print "]" }' | cat
}

# Destroy, format, and mount disks
set_disks() {
  local diskcfg="${1}"
  if [[ -e $diskcfg ]]; then
    lsblk -o ID-LINK,NAME,FSTYPE,LABEL,SIZE,FSUSE%,MOUNTPOINTS --tree=ID-LINK
    # Destroy & format disks
    disks="$(get_disks "$diskcfg")"
    disko "$diskcfg" -m destroy,format,mount --dry-run &>/dev/null
    if [[ $disks != "[]" ]]; then
      disko "$diskcfg" -m destroy --arg disks "$disks"
      disko "$diskcfg" -m format --arg disks "$disks"
    fi
    # Mount disks
    disko "$diskcfg" -m mount
  fi
}

# Offer to receive/import the host age identity ahead of nixos installation.
# It is the only private item a host needs; the rest derives from the root.
set_hostkey() {
  local hostdir="${1}" storage="${2}" hostname private public
  hostname="$(basename "$hostdir")"
  { read -r private && read -r public; } < <(nix run /etc/nixos#sshed paths "$storage" "$hostdir")
  if gum confirm "Configure host identity?" --affirmative="Now" --negative="Later"; then
    if gum confirm "Receive identity from another host or manually type hex?" \
      --affirmative="Receive identity" --negative="Import 32-byte hex"; then
      nix run /etc/nixos#sshed receive "$private" "$public"
    else
      nix run /etc/nixos#sshed import "$private" "$public" "$hostname"
    fi
  fi
}

main "${@-}"
