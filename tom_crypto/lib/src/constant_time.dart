/// Comparing secrets — MACs, tags, tokens, password hashes — without leaking
/// where they differ through how long the comparison took.
library;

/// Whether [a] and [b] hold the same bytes, compared in time that depends
/// only on their length, never on where (or whether) they differ.
///
/// Two lists of different lengths are unequal at once: a length is not the
/// secret a tag or a token is, and every caller compares values of a fixed,
/// public length. Each element is compared by its low eight bits, as a byte.
bool tomConstantTimeBytesEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= (a[i] ^ b[i]) & 0xff;
  }
  return difference == 0;
}
