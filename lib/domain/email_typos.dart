import 'email_address.dart';

/// Well-known email domains people often mistype.
const commonEmailDomains = [
  'gmail.com',
  'googlemail.com',
  'yahoo.com',
  'hotmail.com',
  'outlook.com',
  'live.com',
  'msn.com',
  'icloud.com',
  'me.com',
  'mac.com',
  'aol.com',
  'comcast.net',
  'verizon.net',
  'att.net',
  'sbcglobal.net',
  'protonmail.com',
  'proton.me',
];

/// Endings typed by mistake, and what was meant.
const _endingTypos = {
  'con': 'com',
  'cmo': 'com',
  'ocm': 'com',
  'vom': 'com',
  'xom': 'com',
  'cpm': 'com',
  'comm': 'com',
  'ogr': 'org',
  'orh': 'org',
  'rog': 'org',
  'prg': 'org',
  'nte': 'net',
  'ner': 'net',
  'ude': 'edu',
  'eud': 'edu',
};

/// A likely intended address when [email]'s domain looks like a typo of a
/// common one (e.g. "gmial.com" → "gmail.com", "school.ogr" → "school.org"),
/// or null.
String? suggestEmailFix(String email) {
  final value = email.trim();
  if (!EmailAddress.isValid(value)) return null;
  final at = value.lastIndexOf('@');
  final local = value.substring(0, at);
  final domain = value.substring(at + 1).toLowerCase();
  if (commonEmailDomains.contains(domain)) return null;

  for (final known in commonEmailDomains) {
    if (_editDistance(domain, known) == 1) return '$local@$known';
  }
  final dot = domain.lastIndexOf('.');
  final ending = domain.substring(dot + 1);
  final fixed = _endingTypos[ending];
  if (fixed != null) return '$local@${domain.substring(0, dot + 1)}$fixed';
  return null;
}

/// Edits (insert, delete, change, or swap two neighbours) to turn a into b.
int _editDistance(String a, String b) {
  final d = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
  for (var i = 0; i <= a.length; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= b.length; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var best = [
        d[i - 1][j] + 1,
        d[i][j - 1] + 1,
        d[i - 1][j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (i > 1 &&
          j > 1 &&
          a[i - 1] == b[j - 2] &&
          a[i - 2] == b[j - 1] &&
          d[i - 2][j - 2] + 1 < best) {
        best = d[i - 2][j - 2] + 1;
      }
      d[i][j] = best;
    }
  }
  return d[a.length][b.length];
}
