/// pub.dev's limit on new versions: at most [pubVersionLimit] versions of
/// one package per rolling 24 hours. When a package has that many in the
/// last day, the next upload is possible once the oldest of them is a day
/// old.
library;

/// The versions of one package pub.dev takes per rolling day.
const pubVersionLimit = 12;

/// The retry used when the version limit is not what stops an upload (a
/// new package's own limit, pub.dev unreachable).
const rateLimitFallback = Duration(minutes: 5);

const _day = Duration(hours: 24);

/// How long to wait before pub.dev takes another version, given the upload
/// times [published] at [now]: until the oldest of the last
/// [pubVersionLimit] is a day old, plus a minute; [Duration.zero] when
/// fewer than [pubVersionLimit] were published in the last day. Never more
/// than a day.
Duration versionLimitWait(Iterable<DateTime> published, DateTime now) {
  final recent = [
    for (final t in published)
      if (now.difference(t) < _day) t,
  ]..sort();
  if (recent.length < pubVersionLimit) return Duration.zero;
  final oldest = recent[recent.length - pubVersionLimit];
  var wait = oldest.add(_day).difference(now) + const Duration(minutes: 1);
  if (wait < const Duration(minutes: 1)) wait = const Duration(minutes: 1);
  if (wait > _day) wait = _day;
  return wait;
}

/// The wait after an upload pub.dev refused for its rate limit: the version
/// limit's wait when that is what stops it, else [rateLimitFallback].
Duration rateLimitRetryWait(Iterable<DateTime> published, DateTime now) {
  final wait = versionLimitWait(published, now);
  return wait == Duration.zero ? rateLimitFallback : wait;
}
