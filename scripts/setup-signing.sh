#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="InvokeCat Local Signing"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$CERT_NAME\""; then
  echo "✓ Code signing certificate '$CERT_NAME' already exists."
  exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/cert.cfg" <<EOF
[req]
distinguished_name = req_dn
x509_extensions = codesign_ext
prompt = no

[req_dn]
CN = $CERT_NAME

[codesign_ext]
keyUsage = digitalSignature
extendedKeyUsage = codeSigning
basicConstraints = CA:FALSE
EOF

echo "==> Generating 10-year local code signing certificate '$CERT_NAME'..."
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$TMP_DIR/key.pem" \
  -out "$TMP_DIR/cert.pem" \
  -days 3650 \
  -config "$TMP_DIR/cert.cfg" 2>/dev/null

openssl pkcs12 -export -legacy \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -out "$TMP_DIR/cert.p12" \
  -passout pass:invokecat 2>/dev/null || \
openssl pkcs12 -export \
  -inkey "$TMP_DIR/key.pem" \
  -in "$TMP_DIR/cert.pem" \
  -out "$TMP_DIR/cert.p12" \
  -passout pass:invokecat 2>/dev/null

echo "==> Importing into login keychain..."
security import "$TMP_DIR/cert.p12" \
  -k "$HOME/Library/Keychains/login.keychain-db" \
  -P invokecat \
  -T /usr/bin/codesign

echo "==> Marking certificate as trusted for Code Signing (macOS may prompt for login password)..."
security add-trusted-cert -r trustRoot -p codeSign \
  -k "$HOME/Library/Keychains/login.keychain-db" \
  "$TMP_DIR/cert.pem"

echo "✓ Done! Future builds via ./scripts/bundle.sh will automatically sign with '$CERT_NAME',"
echo "  so macOS Accessibility permissions persist across updates."
