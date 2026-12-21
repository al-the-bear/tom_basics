"""Builds an encrypted PKCS #8 key with PBES2 / PBKDF2 and a chosen PRF,
independently of the code under test: Python's hashlib derives the key,
LibreSSL's `openssl enc` encrypts, the DER is written here by hand."""
import base64
import hashlib
import os
import subprocess
import sys


def tlv(tag, body):
    n = len(body)
    if n < 0x80:
        ln = bytes([n])
    else:
        b = n.to_bytes((n.bit_length() + 7) // 8, 'big')
        ln = bytes([0x80 | len(b)]) + b
    return bytes([tag]) + ln + body


def oid(dotted):
    a = [int(x) for x in dotted.split('.')]
    out = bytes([40 * a[0] + a[1]])
    for v in a[2:]:
        chunk = [v % 128]
        v //= 128
        while v:
            chunk.insert(0, 0x80 | (v % 128))
            v //= 128
        out += bytes(chunk)
    return tlv(0x06, out)


def integer(v):
    return tlv(0x02, v.to_bytes((v.bit_length() + 8) // 8, 'big'))


def seq(*parts):
    return tlv(0x30, b''.join(parts))


def octets(b):
    return tlv(0x04, b)


NULL = b'\x05\x00'

src, out, prf, bits, password = sys.argv[1:6]
plain = open(src, 'rb').read()
salt = os.urandom(16)
iv = os.urandom(16)
iterations = 4096
digest = {'1.2.840.113549.2.7': 'sha1', '1.2.840.113549.2.9': 'sha256', '1.2.840.113549.2.11': 'sha512'}[prf]
key = hashlib.pbkdf2_hmac(digest, password.encode(), salt, iterations,
                          int(bits) // 8)
cipher = {'256': 'aes-256-cbc', '128': 'aes-128-cbc'}[bits]
ct = subprocess.run(
    ['openssl', 'enc', '-' + cipher, '-K', key.hex(), '-iv', iv.hex()],
    input=plain, capture_output=True, check=True).stdout
enc_oid = {'256': '2.16.840.1.101.3.4.1.42', '128': '2.16.840.1.101.3.4.1.2'}[bits]
alg = seq(
    oid('1.2.840.113549.1.5.13'),
    seq(
        seq(oid('1.2.840.113549.1.5.12'),
            seq(octets(salt), integer(iterations), seq(oid(prf), NULL))),
        seq(oid(enc_oid), octets(iv)),
    ),
)
der = seq(alg, octets(ct))
b64 = base64.b64encode(der).decode()
lines = [b64[i:i + 64] for i in range(0, len(b64), 64)]
with open(out, 'w') as f:
    f.write('-----BEGIN ENCRYPTED PRIVATE KEY-----\n' + '\n'.join(lines) +
            '\n-----END ENCRYPTED PRIVATE KEY-----\n')
