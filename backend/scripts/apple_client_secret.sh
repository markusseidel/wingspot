#!/usr/bin/env bash
# Makes the "secret key" that Supabase needs for the Apple provider (Authentication > Providers > Apple), from the Sign in with Apple
# .p8 key file. The key stays on this Mac: the token goes to the clipboard, never to the screen, and is pasted into the Supabase
# dashboard only. Apple lets the token live 6 months at most, so run this again before that (put a reminder in the calendar).
#
#   backend/scripts/apple_client_secret.sh <services-id> <key-id> </path/to/AuthKey_XXXX.p8> [team-id]
#
# The Team ID is read from ios/project.yml when it is not given. Needs node (any recent version) and macOS (pbcopy).
set -euo pipefail

[[ $# -ge 3 ]] || { sed -n '2,9p' "$0" >&2; exit 2; }
services_id="$1"; key_id="$2"; key_file="$3"
team_id="${4:-$(sed -n 's/.*DEVELOPMENT_TEAM: *"\{0,1\}\([A-Z0-9]\{10\}\).*/\1/p' "$(dirname "$0")/../../ios/project.yml" | head -1)}"
[[ -f "$key_file" ]] || { echo "No key file at $key_file" >&2; exit 2; }
[[ -n "$team_id" ]] || { echo "Give the Team ID as the 4th argument." >&2; exit 2; }

token=$(SERVICES_ID="$services_id" KEY_ID="$key_id" TEAM_ID="$team_id" KEY_FILE="$key_file" node -e '
  const fs = require("fs"), crypto = require("crypto");
  const b64 = (x) => Buffer.from(x).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const head = b64(JSON.stringify({ alg: "ES256", kid: process.env.KEY_ID }));
  // 175 days: under the 6 months (15777000 s) Apple allows.
  const body = b64(JSON.stringify({ iss: process.env.TEAM_ID, iat: now, exp: now + 175 * 86400, aud: "https://appleid.apple.com", sub: process.env.SERVICES_ID }));
  const sig = crypto.sign("sha256", Buffer.from(head + "." + body), { key: fs.readFileSync(process.env.KEY_FILE), dsaEncoding: "ieee-p1363" });
  process.stdout.write(head + "." + body + "." + b64(sig));
')
printf '%s' "$token" | pbcopy
echo "The token is on the clipboard (not shown). Paste it into Supabase > Authentication > Providers > Apple > Secret key."
echo "Services ID $services_id, key $key_id, team $team_id. Valid until $(date -v+175d +%Y-%m-%d): remind yourself a few weeks before."
