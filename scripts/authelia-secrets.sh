#!/usr/bin/env bash
# Creates the generated secrets of a host in secrets/<host>.yaml: Authelia's
# (modules/authelia) and agentgateway's client key (modules/agentgateway, also
# copied to secrets/callisto.yaml for dictation).
# Only the missing ones are made, so it is safe to run again; nothing is printed.
# Usage: scripts/authelia-secrets.sh [host] [user] [oidc-client...]
#   e.g. scripts/authelia-secrets.sh jupiter sv open-webui paperless
# Asks for the user's password (hidden) when its hash is missing.
# Needs a key that can decrypt the file (see .sops.yaml).
set -euo pipefail

host=${1:-jupiter}
user=${2:-sv}
shift 2 2>/dev/null || shift $#
if [ $# -gt 0 ]; then clients=("$@"); else clients=(open-webui paperless); fi
cd "$(dirname "$0")/.."
file="secrets/$host.yaml"
[ -e "$file" ] || { echo "$file does not exist yet." >&2; exit 1; }

run() { nix shell nixpkgs#authelia nixpkgs#openssl nixpkgs#sops nixpkgs#jq -c "$@"; }
have() { sops -d --extract "[\"$1\"]" "${2:-$file}" >/dev/null 2>&1; }
get() { sops -d --extract "[\"$1\"]" "${2:-$file}"; }
put() { sops set "${3:-$file}" "[\"$1\"]" "$(printf '%s' "$2" | jq -Rs .)"; echo "  + $1 (${3:-$file})"; }
random() { run openssl rand -base64 64 | tr -d '\n/+='; }

for name in authelia-jwt-secret authelia-session-secret authelia-storage-key authelia-oidc-hmac-secret; do
  have "$name" || put "$name" "$(random)"
done

have authelia-oidc-issuer-key || put authelia-oidc-issuer-key "$(run openssl genrsa 4096 2>/dev/null)"

if ! have "authelia-$user-password-hash"; then
  [ -t 0 ] || { echo "The password prompts need a terminal: run this in a shell, not through a pipe." >&2; exit 1; }
  read -r -s -p "Authelia password for $user (hidden): " pw; echo
  read -r -s -p "Again: " pw2; echo
  [ -n "$pw" ] && [ "$pw" = "$pw2" ] || { echo "Empty or different: nothing changed." >&2; exit 1; }
  hash=$(run authelia crypto hash generate argon2 --password "$pw" | sed -n 's/^Digest: //p')
  unset pw pw2
  put "authelia-$user-password-hash" "$hash"
fi

# Gmail app password for the one-time codes (myaccount.google.com/apppasswords)
if ! have authelia-smtp-password; then
  [ -t 0 ] || { echo "The password prompts need a terminal: run this in a shell, not through a pipe." >&2; exit 1; }
  read -r -s -p "Gmail app password for Authelia's e-mails (hidden): " smtp; echo
  [ -n "$smtp" ] || { echo "Empty: nothing changed." >&2; exit 1; }
  put authelia-smtp-password "${smtp// /}"
  unset smtp
fi

# OIDC clients: the plain secret goes to the app, its digest to Authelia
for c in "${clients[@]}"; do
  have "authelia-$c-client-secret" && have "authelia-$c-client-digest" && continue
  out=$(run authelia crypto hash generate pbkdf2 --variant sha512 --random --random.length 72 --random.charset rfc3986)
  put "authelia-$c-client-secret" "$(sed -n 's/^Random Password: //p' <<<"$out")"
  put "authelia-$c-client-digest" "$(sed -n 's/^Digest: //p' <<<"$out")"
done

# agentgateway: one key for every client; callisto needs it too (dictation)
have agentgateway-client-key || put agentgateway-client-key "$(random)"
if [ "$host" = jupiter ] && [ -e secrets/callisto.yaml ] &&
  [ "$(get agentgateway-client-key secrets/callisto.yaml 2>/dev/null)" != "$(get agentgateway-client-key)" ]; then
  put agentgateway-client-key "$(get agentgateway-client-key)" secrets/callisto.yaml
fi

# Tokens that only exist once the services run (made in their UIs, then stored
# with scripts/set-secret.sh). sops-nix fails the whole activation on a missing
# secret, so a placeholder keeps the first deploy going; the service using it
# just fails to log in until the real token is set.
if [ "$host" = jupiter ]; then
  for name in n8n-mcp-token paperless-gpt-api-token; do
    have "$name" || put "$name" "placeholder-set-me"
  done
fi

echo "Done. Commit secrets/ (callisto.yaml too, if it changed), then deploy."
