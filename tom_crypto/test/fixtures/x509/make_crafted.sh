#!/usr/bin/env bash
# Makes the crafted certificates of test/x509_test.dart (OpenSSL 3):
#   crafted_root.pem          self-signed P-384 CA
#   crafted_not_ca.pem        P-256, signed by the root, basicConstraints cA=false
#   crafted_by_not_ca.pem     P-256 leaf signed by crafted_not_ca
#   crafted_ca_len0.pem       P-256 CA, pathlen 0, signed by the root
#   crafted_sub_ca.pem        P-256 CA signed by crafted_ca_len0 (exceeds pathlen 0)
#   crafted_by_sub_ca.pem     leaf signed by crafted_sub_ca
#   crafted_critical.pem      leaf signed by the root with a critical unknown
#                             extension (1.3.6.1.4.1.99999.1)
#   crafted_rsa_pss.pem       self-signed RSA-PSS certificate (SHA-256, MGF1
#                             SHA-256, salt 32; an id-RSASSA-PSS key)
#   crafted_rsa_pss_sha1.pem  self-signed RSA-PSS certificate with SHA-1, which
#                             the reader refuses
#   crafted_root.crl.pem      CRL by the root revoking crafted_not_ca
#                             (keyCompromise), nextUpdate in 30 days
# Run from this folder: ./make_crafted.sh [openssl]
set -euo pipefail
OPENSSL=${1:-openssl}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
days=36500

key() { "$OPENSSL" genpkey -algorithm EC -pkeyopt "ec_paramgen_curve:$1" -out "$work/$2.key" 2>/dev/null; }

key P-384 root
"$OPENSSL" req -x509 -new -key "$work/root.key" -sha384 -days $days -subj '/CN=Crafted Root' \
  -addext 'basicConstraints=critical,CA:TRUE' -addext 'keyUsage=critical,keyCertSign,cRLSign' \
  -out crafted_root.pem

# issue <name> <issuer> <subject> <extensions>
issue() {
  key P-256 "$1"
  "$OPENSSL" req -new -key "$work/$1.key" -subj "/CN=$3" -out "$work/$1.csr"
  printf '%s\n' "$4" > "$work/$1.ext"
  "$OPENSSL" x509 -req -in "$work/$1.csr" -CA "crafted_$2.pem" -CAkey "$work/$2.key" \
    -set_serial "0x$("$OPENSSL" rand -hex 16)" -days $days -sha256 -extfile "$work/$1.ext" -out "crafted_$1.pem" 2>/dev/null
}

issue not_ca root 'Crafted Not CA' 'basicConstraints=critical,CA:FALSE'
issue by_not_ca not_ca 'Crafted Leaf Of Not CA' 'basicConstraints=CA:FALSE'
issue ca_len0 root 'Crafted CA Len0' $'basicConstraints=critical,CA:TRUE,pathlen:0\nkeyUsage=critical,keyCertSign'
issue sub_ca ca_len0 'Crafted Sub CA' $'basicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign'
issue by_sub_ca sub_ca 'Crafted Leaf Of Sub CA' 'basicConstraints=CA:FALSE'
issue critical root 'Crafted Critical' $'basicConstraints=CA:FALSE\n1.3.6.1.4.1.99999.1=critical,ASN1:NULL'

"$OPENSSL" genpkey -algorithm RSA-PSS -pkeyopt rsa_keygen_bits:2048 -out "$work/pss.key" 2>/dev/null
"$OPENSSL" req -x509 -new -key "$work/pss.key" -days $days -subj '/CN=Crafted PSS' -out crafted_rsa_pss.pem

# An rsaEncryption key signing with RSA-PSS, SHA-1 and a 20-byte salt: the
# parameters RFC 4055 makes the default.
"$OPENSSL" genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$work/rsa.key" 2>/dev/null
"$OPENSSL" req -x509 -new -key "$work/rsa.key" -days $days -subj '/CN=Crafted PSS SHA-1' \
  -sha1 -sigopt rsa_padding_mode:pss -sigopt rsa_pss_saltlen:20 -out crafted_rsa_pss_sha1.pem

# The root's CRL revoking crafted_not_ca, through `openssl ca`'s database.
mkdir -p "$work/ca"
: > "$work/ca/index.txt"
cat > "$work/ca/ca.cnf" <<CNF
[ca]
default_ca = root
[root]
database = $work/ca/index.txt
certificate = crafted_root.pem
private_key = $work/root.key
default_md = sha384
default_crl_days = 30
crlnumber = $work/ca/crlnumber
CNF
echo 01 > "$work/ca/crlnumber"
"$OPENSSL" ca -config "$work/ca/ca.cnf" -revoke crafted_not_ca.pem -crl_reason keyCompromise 2>/dev/null
"$OPENSSL" ca -config "$work/ca/ca.cnf" -gencrl -out crafted_root.crl.pem 2>/dev/null

rm -f ./*.srl
