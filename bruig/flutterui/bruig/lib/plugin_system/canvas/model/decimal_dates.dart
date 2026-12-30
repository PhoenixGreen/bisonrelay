// decimal_dates.dart is a date as a timeline holds it: a year and how far
// through it, 2026.45 for mid-June 2026, so dates and plain years sit on
// one axis. A sheet cell written as a date ("2026-06-15", "2026-06") reads
// as one (cellNumber), and a timeline writes it back as a date, not
// "2026.45".

/// monthNames and dayNames are the months and the days of the week by name,
/// January and Monday first; their first three letters are the short ones.
const monthNames = [
  "January", "February", "March", "April", "May", "June", //
  "July", "August", "September", "October", "November", "December",
];
const dayNames = [
  "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", //
  "Saturday", "Sunday",
];

/// ordinalNumber is [n] as an ordinal in figures: 1st, 2nd, 3rd, 4th,
/// 11th, 21st; nought and less as they are. (speech_text's ordinal is one
/// in words.)
String ordinalNumber(int n) {
  if (n <= 0) return "$n";
  var teen = (n % 100) >= 11 && (n % 100) <= 13;
  var end = teen
      ? "th"
      : switch (n % 10) { 1 => "st", 2 => "nd", 3 => "rd", _ => "th" };
  return "$n$end";
}

/// shortName is [name] as a short month or day: "Jan", "Mon".
String shortName(String name) => name.substring(0, 3);

/// _yearOf is [d] as a year and how far through it.
double _yearOf(DateTime d) {
  var start = DateTime.utc(d.year);
  var days = DateTime.utc(d.year + 1).difference(start).inDays;
  return d.year +
      DateTime.utc(d.year, d.month, d.day).difference(start).inDays / days;
}

/// dateOfYear is the day [y] falls on.
DateTime dateOfYear(double y) {
  var year = y.floor();
  var start = DateTime.utc(year);
  var days = DateTime.utc(year + 1).difference(start).inDays;
  return start.add(Duration(days: ((y - year) * days).round()));
}

/// isoDateYear reads "2026-06-15" or "2026-06" as a year and how far
/// through it, or null for anything else.
double? isoDateYear(String text) {
  var m = RegExp(r'^(\d{4})-(\d{1,2})(?:-(\d{1,2}))?$').firstMatch(text.trim());
  if (m == null) return null;
  var month = int.parse(m.group(2)!), day = int.parse(m.group(3) ?? "1");
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return _yearOf(DateTime.utc(int.parse(m.group(1)!), month, day));
}

/// writeDate is [y] as a date: "Jun 2026" on a month's first day, else
/// "15 Jun 2026" -- and a whole year as itself ("2030"): a deadline given
/// only as a year, among dates, is not said to fall in January.
String writeDate(double y) {
  if (y == y.roundToDouble()) return "${y.round()}";
  var d = dateOfYear(y);
  var month = "${shortName(monthNames[d.month - 1])} ${d.year}";
  return d.day == 1 ? month : "${d.day} $month";
}

/// monthLabel is the month [y] starts: its name, or the year at January.
String monthLabel(double y) {
  var d = dateOfYear(y);
  return d.month == 1 ? "${d.year}" : shortName(monthNames[d.month - 1]);
}

/// monthStarts are the first days of every [every] months from [lo] to
/// [hi], as years: a short timeline's ticks.
List<double> monthStarts(double lo, double hi, int every) {
  var d = dateOfYear(lo);
  var at = DateTime.utc(d.year, d.month);
  if (_yearOf(at) < lo - 1e-9) at = DateTime.utc(at.year, at.month + 1);
  var out = <double>[];
  while (_yearOf(at) <= hi + 1e-9 && out.length < 400) {
    if ((at.month - 1) % every == 0) out.add(_yearOf(at));
    at = DateTime.utc(at.year, at.month + 1);
  }
  return out;
}

/// gapWords is a time between two dates [d] years long: "12 days",
/// "3 mo", "2 yrs 3 mo".
String gapWords(double d) {
  var days = (d * 365.25).round();
  if (days < 45) return "$days day${days == 1 ? "" : "s"}";
  var months = (d * 12).round();
  if (months < 12) return "$months mo";
  var years = months ~/ 12, rest = months % 12;
  var y = "$years yr${years == 1 ? "" : "s"}";
  return rest == 0 ? y : "$y $rest mo";
}

/// inYears is whether [v] reads as a year or a date through one, 1000 to
/// 3000: a timeline's dates, not a count.
bool inYears(double v) => v > 1000 && v < 3000;

/// isYear is whether [v] is a whole year.
bool isYear(double v) => inYears(v) && v == v.roundToDouble();

/// yearsWords is a gap of [d] whole years: "same year", "1 yr", "12 yrs".
String yearsWords(double d) {
  var n = d.round();
  return n == 0 ? "same year" : "$n yr${n == 1 ? "" : "s"}";
}
