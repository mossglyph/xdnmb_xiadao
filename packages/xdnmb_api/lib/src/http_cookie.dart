/// Pure-Dart HTTP Cookie parser & serializer compatible across Native & Web.
class HttpCookie {
  String name;
  String value;
  DateTime? expires;
  int? maxAge;
  String? domain;
  String? path;
  bool secure;
  bool httpOnly;

  HttpCookie(
    this.name,
    this.value, {
    this.expires,
    this.maxAge,
    this.domain,
    this.path,
    this.secure = false,
    this.httpOnly = true,
  });

  String get toCookie => '$name=$value';

  factory HttpCookie.fromSetCookieValue(String s) {
    final parts = s.split(';');
    if (parts.isEmpty) {
      throw FormatException('Invalid Set-Cookie value: $s');
    }

    final first = parts.first.trim();
    final eqIdx = first.indexOf('=');
    if (eqIdx <= 0) {
      throw FormatException('Invalid Set-Cookie name=value pair: $s');
    }

    final name = first.substring(0, eqIdx).trim();
    final value = first.substring(eqIdx + 1).trim();

    DateTime? expires;
    int? maxAge;
    String? domain;
    String? path;
    bool secure = false;
    bool httpOnly = false;

    for (var i = 1; i < parts.length; i++) {
      final attr = parts[i].trim();
      if (attr.isEmpty) continue;
      final idx = attr.indexOf('=');
      if (idx < 0) {
        final lower = attr.toLowerCase();
        if (lower == 'secure') {
          secure = true;
        } else if (lower == 'httponly') {
          httpOnly = true;
        }
        continue;
      }

      final attrName = attr.substring(0, idx).trim().toLowerCase();
      final attrVal = attr.substring(idx + 1).trim();
      switch (attrName) {
        case 'expires':
          expires = _tryParseHttpDate(attrVal);
          break;
        case 'max-age':
          maxAge = int.tryParse(attrVal);
          if (maxAge != null && expires == null) {
            expires = DateTime.now().toUtc().add(Duration(seconds: maxAge));
          }
          break;
        case 'domain':
          domain = attrVal;
          break;
        case 'path':
          path = attrVal;
          break;
      }
    }

    return HttpCookie(
      name,
      value,
      expires: expires,
      maxAge: maxAge,
      domain: domain,
      path: path,
      secure: secure,
      httpOnly: httpOnly,
    );
  }

  /// Splits a combined `Set-Cookie` header value into individual cookie strings
  /// without splitting on the comma inside `Expires=Wed, 21 Oct 2026 ...`.
  static List<HttpCookie> parseSetCookieHeader(String headerValue) {
    final result = <HttpCookie>[];
    final rawCookies = headerValue.split(RegExp(r',(?!\s*\d{1,2}[\s\-])'));
    for (final raw in rawCookies) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      try {
        result.add(HttpCookie.fromSetCookieValue(trimmed));
      } catch (_) {}
    }
    return result;
  }

  @override
  String toString() {
    final sb = StringBuffer('$name=$value');
    if (expires != null) {
      sb.write('; Expires=${_formatHttpDate(expires!.toUtc())}');
    }
    if (maxAge != null) {
      sb.write('; Max-Age=$maxAge');
    }
    if (domain != null && domain!.isNotEmpty) {
      sb.write('; Domain=$domain');
    }
    if (path != null && path!.isNotEmpty) {
      sb.write('; Path=$path');
    }
    if (secure) {
      sb.write('; Secure');
    }
    if (httpOnly) {
      sb.write('; HttpOnly');
    }
    return sb.toString();
  }
}

const List<String> _weekdays = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatHttpDate(DateTime date) {
  final utc = date.toUtc();
  final wd = _weekdays[utc.weekday - 1];
  final d = utc.day.toString().padLeft(2, '0');
  final m = _months[utc.month - 1];
  final y = utc.year.toString().padLeft(4, '0');
  final hh = utc.hour.toString().padLeft(2, '0');
  final mm = utc.minute.toString().padLeft(2, '0');
  final ss = utc.second.toString().padLeft(2, '0');
  return '$wd, $d $m $y $hh:$mm:$ss GMT';
}

DateTime? _tryParseHttpDate(String input) {
  final iso = DateTime.tryParse(input);
  if (iso != null) return iso.toUtc();

  // RFC 1123 / RFC 850: e.g. "Wed, 21 Oct 2026 07:28:00 GMT" or "21-Oct-2026 07:28:00 GMT"
  final cleaned = input.contains(',')
      ? input.substring(input.indexOf(',') + 1).trim()
      : input.trim();
  final match = RegExp(
    r'^(\d{1,2})[\s\-]([A-Za-z]{3})[\s\-](\d{2,4})\s+(\d{2}):(\d{2}):(\d{2})',
  ).firstMatch(cleaned);
  if (match == null) return null;

  final day = int.tryParse(match.group(1)!);
  final monthStr = match.group(2)!.toLowerCase();
  var year = int.tryParse(match.group(3)!);
  final hour = int.tryParse(match.group(4)!);
  final minute = int.tryParse(match.group(5)!);
  final second = int.tryParse(match.group(6)!);

  if (day == null ||
      year == null ||
      hour == null ||
      minute == null ||
      second == null) {
    return null;
  }
  if (year < 100) {
    year += year >= 70 ? 1900 : 2000;
  }

  final monthIdx =
      _months.indexWhere((m) => m.toLowerCase() == monthStr);
  if (monthIdx < 0) return null;

  return DateTime.utc(year, monthIdx + 1, day, hour, minute, second);
}
