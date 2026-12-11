#!/usr/bin/env bash

valid_eeed_port() {
  [[ $1 =~ ^[1-9][0-9]{0,4}$ ]] && (( $1 <= 65535 ))
}

read_eeed_port() {
  local port
  if [[ ! -e "$1" ]]; then
    printf '4747\n'
    return
  fi
  port=$(sed -nE 's/^[[:space:]]*<Server([^>]*[[:space:]])port="([0-9]+)".*/\2/p' "$1") || return
  valid_eeed_port "$port" || return 1
  printf '%s\n' "$port"
}

write_eeed_port() {
  local config=$1 port=$2 previous
  valid_eeed_port "$port" && [[ -f "$config" && ! -L "$config" ]] || return 1
  previous=$(read_eeed_port "$config") || return
  if [[ "$previous" != "$port" ]]; then
    sed -i -E "/^[[:space:]]*<Server[[:space:]]/s/([[:space:]]port=\")${previous}(\")/\1${port}\2/" "$config" || return
  fi
  [[ $(read_eeed_port "$config") == "$port" ]]
}
