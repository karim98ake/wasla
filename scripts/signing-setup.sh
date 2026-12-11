#!/bin/bash
# Island · a local code-signing identity « Island Local », so macOS keeps the permissions it gave
# (Accessibilité, Enregistrement d'écran, Micro, Calendrier) when the app is rebuilt. Ad-hoc signing
# makes every build a new app for macOS.
#
# Everything lives in ~/Library/Application Support/Island/signing: its own keychain file (not the
# login keychain, not in the search list), its random password (chmod 600), nothing in git.
# Undo: delete that folder; run.sh then signs ad hoc again.
set -euo pipefail
DIR="$HOME/Library/Application Support/Island/signing"
KC="$DIR/island.keychain-db"
NAME="Island Local"
[ -f "$KC" ] && { echo "deja kayn: $KC"; exit 0; }

mkdir -p "$DIR"; chmod 700 "$DIR"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PW=$(/usr/bin/openssl rand -hex 24); printf '%s' "$PW" > "$DIR/pass"; chmod 600 "$DIR/pass"
P12PW=$(/usr/bin/openssl rand -hex 16)

cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
# LibreSSL (/usr/bin/openssl): its .p12 is the kind `security import` reads
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -out "$TMP/island.p12" -passout "pass:$P12PW"

security create-keychain -p "$PW" "$KC"
security set-keychain-settings "$KC"                 # no auto-lock timer
security unlock-keychain -p "$PW" "$KC"
security import "$TMP/island.p12" -k "$KC" -P "$P12PW" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PW" "$KC" >/dev/null
cp "$TMP/cert.pem" "$DIR/island-local.pem"
echo "Island Local: $(/usr/bin/openssl x509 -in "$TMP/cert.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)"
