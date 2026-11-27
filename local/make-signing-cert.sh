#!/bin/zsh
# Create a self-signed code-signing certificate in the login keychain (once).
# Signing every build with the same certificate lets macOS keep the app's
# permissions across rebuilds. An ad-hoc signature changes on every build.
set -e
NAME="VoiceInk Local Signing"
if security find-identity -p codesigning | grep -q "\"$NAME\""; then
  echo "Certificate \"$NAME\" already exists."
  exit 0
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/cert.cnf" <<CNF
[req]
distinguished_name=dn
x509_extensions=v3
prompt=no
[dn]
CN=$NAME
[v3]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
password=$(/usr/bin/openssl rand -hex 12)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/cert.cnf" \
  -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
  -out "$tmp/cert.p12" -passout "pass:$password" -name "$NAME"
security import "$tmp/cert.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$password" -T /usr/bin/codesign
echo "Created \"$NAME\" in the login keychain."
