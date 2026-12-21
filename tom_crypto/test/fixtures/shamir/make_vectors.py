"""Known vectors for TomShamir, computed independently of the Dart code.

GF(2^8) arithmetic here uses log and exp tables over the generator 3 (the
Dart code multiplies bit by bit), checked against FIPS-197's worked products
first. The random bytes are a fixed stream, drawn in the order TomShamir.split
draws them: the 8-byte set id, then threshold - 1 coefficients per secret
byte. Prints the share texts of the split and the secret's Lagrange
reconstruction from shares 1, 3 and 5.

    python3 make_vectors.py
"""
import base64

EXP = [0] * 512
LOG = [0] * 256
x = 1
for i in range(255):
    EXP[i] = x
    LOG[x] = i
    # x * 3 = x * 2 xor x, reduced by the AES polynomial 0x11b
    x2 = (x << 1) ^ (0x11b if x & 0x80 else 0)
    x = x2 ^ x
for i in range(255, 512):
    EXP[i] = EXP[i - 255]


def mul(a, b):
    if a == 0 or b == 0:
        return 0
    return EXP[LOG[a] + LOG[b]]


def inv(a):
    return EXP[255 - LOG[a]]


# FIPS-197 § 4.2: {57} * {83} = {c1}, {57} * {13} = {fe}; § 5.1.1: the
# inverse of {53} is {ca}.
assert mul(0x57, 0x83) == 0xC1
assert mul(0x57, 0x13) == 0xFE
assert inv(0x53) == 0xCA

SECRET = bytes(range(0x10, 0x30))  # 32 bytes
SHARES, THRESHOLD = 5, 3


def stream():
    n = 0
    while True:
        yield (n * 37 + 11) & 0xFF
        n += 1


rnd = stream()


def draw(k):
    return bytes(next(rnd) for _ in range(k))


set_id = draw(8)
values = [bytearray(len(SECRET)) for _ in range(SHARES)]
for b, s in enumerate(SECRET):
    coeff = [s] + list(draw(THRESHOLD - 1))
    for i in range(SHARES):
        xv = i + 1
        y, p = 0, 1
        for c in coeff:
            y ^= mul(c, p)
            p = mul(p, xv)
        values[i][b] = y


def b32(data):
    return base64.b32encode(data).decode().rstrip('=').lower()


for i in range(SHARES):
    print(f'tomshare1-{THRESHOLD}-{SHARES}-{i + 1}-{set_id.hex()}-{b32(values[i])}')

used = [1, 3, 5]
out = bytearray(len(SECRET))
for b in range(len(SECRET)):
    acc = 0
    for xi in used:
        num = den = 1
        for xj in used:
            if xj != xi:
                num = mul(num, xj)
                den = mul(den, xj ^ xi)
        acc ^= mul(values[xi - 1][b], mul(num, inv(den)))
    out[b] = acc
assert bytes(out) == SECRET
print('restored from 1, 3, 5:', out.hex())
