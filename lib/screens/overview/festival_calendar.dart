import '../../utils/civil_calendar.dart';

/// The example is a civil date in 2026 used only by the design preview.
/// Actual scheduling is separate, below. Never project a sample into another year.
enum Occasion {
  dashain(
    'Dashain',
    1021,
    'Bamboo swing',
    'Rooftop kites',
    0xffffe8bd,
    0xffd9effb,
  ),
  tihar(
    'Tihar',
    1111,
    'Courtyard at dusk',
    'Kukur Tihar',
    0xffffdfac,
    0xffffe8bd,
  ),
  chhath(
    'Chhath Parva',
    1115,
    'Sunrise at the ghat',
    'Offerings on the river',
    0xffffdfbf,
    0xfffce4b9,
  ),
  holi('Holi', 302, 'Gulal market', 'Water fight', 0xffffe0d9, 0xffd5effa),
  tamu(
    'Tamu Lhosar',
    1230,
    'Gurung village',
    'Ghale and patuka',
    0xffd6edf7,
    0xffffe8cf,
  ),
  sonam(
    'Sonam Lhosar',
    119,
    'Damphu rhythm',
    'Tamang courtyard',
    0xfffae3bd,
    0xffd4edf0,
  ),
  gyalpo(
    'Gyalpo Lhosar',
    218,
    'Butter lamps',
    'Monastery pass',
    0xffffe5c2,
    0xffd9e6fd,
  ),
  shiva(
    'Maha Shivaratri',
    215,
    'Pashupati by moonlight',
    'Damaru and trishul',
    0xffdfdff9,
    0xffeadff6,
  ),
  buddha(
    'Buddha Jayanti',
    501,
    'Boudha at dawn',
    'Lumbini’s sacred pond',
    0xffffe7bf,
    0xffcff2e4,
  ),
  nepal(
    'Nepali New Year',
    414,
    'Valley rooftops',
    'Mountain village',
    0xffffe5c7,
    0xffdff2fc,
  ),
  indra(
    'Indra Jatra',
    925,
    'Kumari’s chariot',
    'Lakhe mask',
    0xffffe0c3,
    0xfffce9bc,
  ),
  bisket(
    'Bisket Jatra',
    413,
    'Raising the pole',
    'Wheel of Bhairav',
    0xffdff2ff,
    0xffffddba,
  ),
  teej('Teej', 914, 'Glass bangles', 'Courtyard lamps', 0xffffe2dc, 0xfffce4e4),
  janai(
    'Janai Purnima',
    828,
    'Sacred threads',
    'Gosaikunda',
    0xffffead3,
    0xffd6f0ff,
  ),
  maghi(
    'Maghe Sankranti',
    115,
    'Sesame and chaku',
    'River confluence',
    0xffffedca,
    0xfffce6cd,
  ),
  gai(
    'Gai Jatra',
    829,
    'Garlanded cow',
    'Taha Macha procession',
    0xffffe2b6,
    0xffffebc7,
  ),
  christmas(
    'Christmas',
    1225,
    'Snowy village',
    'Cardinal and baubles',
    0xffd4edf4,
    0xffffe6cb,
  ),
  fitr(
    'Eid al-Fitr',
    321,
    'Shawwal moon',
    'Coffee and ma’amoul',
    0xffcae4ee,
    0xfffde4be,
  ),
  adha(
    'Eid al-Adha',
    528,
    'The flock',
    'Sacred courtyard',
    0xffffe7b4,
    0xffefe2c9,
  ),
  easter(
    'Easter',
    405,
    'Easter lilies',
    'The egg hunt',
    0xffffe4be,
    0xffd7eedb,
  ),
  diwali(
    'Diwali',
    1108,
    'Rangoli',
    'Balcony of lights',
    0xffffe1cc,
    0xffedd9ee,
  ),
  hanukkah(
    'Hanukkah',
    1205,
    'Eight nights',
    'Dreidel and gelt',
    0xffd6e6f7,
    0xffcde8ed,
  ),
  kippur('Yom Kippur', 921, 'Shofar', 'Closing gates', 0xfff2ebd8, 0xfffadabf),
  vesak('Vesak', 501, 'Lotus pond', 'Paper lanterns', 0xffcfece1, 0xffe9defa),
  newYear(
    'New Year',
    101,
    'Midnight on the river',
    'The clock strikes twelve',
    0xffe3ddfa,
    0xffffe9b8,
  ),
  lunar(
    'Lunar New Year',
    217,
    'Lantern parade',
    'Plum blossom',
    0xffffe3c4,
    0xffffede1,
  ),
  nowruz('Nowruz', 321, 'Haft-sin', 'Hyacinth garden', 0xffdbf1e5, 0xffeee4ff),
  songkran(
    'Songkran',
    414,
    'Silver water bowl',
    'Water parade',
    0xffcff0fb,
    0xffd9f5ed,
  ),
  carnival(
    'Carnival',
    217,
    'Samba drums',
    'Venetian twilight',
    0xfffff0ad,
    0xffeed6ec,
  ),
  halloween(
    'Halloween',
    1031,
    'Rooftop familiar',
    'Lantern patch',
    0xffe2d7fd,
    0xffffd9ae,
  ),
  muertos(
    'Día de los Muertos',
    1102,
    'Candlelit ofrenda',
    'Monarchs and cempasúchil',
    0xffffe1c5,
    0xffffe6cc,
  ),
  thanksgiving(
    'Thanksgiving',
    1126,
    'Lattice pie',
    'Wild turkey',
    0xffffe6b2,
    0xfff6e3b4,
  ),
  oktoberfest(
    'Oktoberfest',
    919,
    'Wiesn wheel',
    'Pretzel stall',
    0xffcdeeff,
    0xffdeefff,
  ),
  patrick(
    'St. Patrick’s Day',
    317,
    'Dublin in green',
    'Fiddle and clover',
    0xffcff2e1,
    0xffe2f3c5,
  ),
  autumn(
    'Mid-Autumn Festival',
    925,
    'Moon rabbits',
    'Mooncakes and lanterns',
    0xffe0e4fa,
    0xffffe4ce,
  ),
  love('Valentine’s Day', 214, 'Swan duet', 'Air mail', 0xffffdfe5, 0xffffe2d8),
  bloom(
    'International Women’s Day',
    308,
    'Tulip garden',
    'Mimosa branches',
    0xfff9e3ec,
    0xffffeccc,
  ),
  earth(
    'Earth Day',
    422,
    'Whale sanctuary',
    'Rainforest canopy',
    0xffc9edf4,
    0xffd7f1d0,
  ),
  workers(
    'International Workers’ Day',
    501,
    'City builders',
    'Tools of the trade',
    0xffffe6c8,
    0xffe2eaf5,
  ),
  birthday('Birthday', 1227, 'Make a wish', 'Balloons', 0xfffce7c7, 0xffdfedff);

  const Occasion(
    this.label,
    this._example,
    this.first,
    this.second,
    this.sky,
    this.secondSky,
  );
  final String label, first, second;
  final int _example, sky, secondSky;
  DateTime get example => DateTime(2026, _example ~/ 100, _example % 100);
}

// Nepal Rastra Bank holiday notices and Gazette. The range represents the
// holiday break. See docs/festival-dates.md for coverage and update procedure.
// Values are Gregorian civil dates, not UTC instants or repeating lunar rules.
const _windows = <(int, int, Occasion)>[
  (20260119, 20260119, Occasion.sonam),
  (20260215, 20260215, Occasion.shiva),
  (20260218, 20260218, Occasion.gyalpo),
  (20260302, 20260303, Occasion.holi),
  (20260321, 20260321, Occasion.fitr),
  (20260501, 20260501, Occasion.buddha),
  (20260528, 20260528, Occasion.adha),
  (20260828, 20260828, Occasion.janai),
  (20260829, 20260829, Occasion.gai),
  (20260914, 20260914, Occasion.teej),
  (20260925, 20260925, Occasion.indra),
  (20261017, 20261023, Occasion.dashain),
  (20261108, 20261112, Occasion.tihar),
  (20261115, 20261115, Occasion.chhath),
  (20270207, 20270207, Occasion.sonam),
  (20270306, 20270306, Occasion.shiva),
  (20270309, 20270309, Occasion.gyalpo),
  (20270321, 20270322, Occasion.holi),

  // Other observances, using daytime civil dates for Hebrew holidays.
  (20260217, 20260217, Occasion.lunar),
  (20260501, 20260501, Occasion.vesak),
  (20260919, 20260919, Occasion.oktoberfest),
  (20260921, 20260921, Occasion.kippur),
  (20260925, 20260925, Occasion.autumn),
  (20261108, 20261108, Occasion.diwali),
  (20261205, 20261212, Occasion.hanukkah),
  (20270206, 20270206, Occasion.lunar),
  (20270520, 20270520, Occasion.vesak),
  (20270915, 20270915, Occasion.autumn),
  (20270918, 20270918, Occasion.oktoberfest),
  (20271011, 20271011, Occasion.kippur),
  (20271029, 20271029, Occasion.diwali),
  (20271225, 20280101, Occasion.hanukkah),
];

const _fixed = {
  101: Occasion.newYear,
  214: Occasion.love,
  308: Occasion.bloom,
  317: Occasion.patrick,
  321: Occasion.nowruz,
  413: Occasion.songkran,
  414: Occasion.songkran,
  415: Occasion.songkran,
  422: Occasion.earth,
  501: Occasion.workers,
  1031: Occasion.halloween,
  1101: Occasion.muertos,
  1102: Occasion.muertos,
  1225: Occasion.christmas,
  1231: Occasion.newYear,
};

// Meeus/Jones/Butcher, Western Gregorian Easter. Mardi Gras is 47 days earlier.
DateTime _easter(int y) {
  final a = y % 19, b = y ~/ 100, c = y % 100;
  final h = (19 * a + b - b ~/ 4 - (b - (b + 8) ~/ 25 + 1) ~/ 3 + 15) % 30;
  final l = (32 + 2 * (b % 4) + 2 * (c ~/ 4) - h - c % 4) % 7;
  final n = h + l - 7 * ((a + 11 * h + 22 * l) ~/ 451) + 114;
  return DateTime(y, n ~/ 31, n % 31 + 1);
}

/// Keep collisions, e.g. Buddha Jayanti, Vesak and Workers’ Day on May 1.
/// Birthday reminders and explicit festival entries take precedence.
List<Occasion> occasionsFor(
  DateTime day, {
  Iterable<String> events = const [],
  Iterable<Occasion> updates = const [],
}) {
  final result = <Occasion>{};
  final titles = events.map((s) => s.trim().toLowerCase()).toSet();
  if (titles.any((s) => RegExp(r'birthday|bday|जन्मदिन').hasMatch(s))) {
    result.add(Occasion.birthday);
  }
  if (titles.isNotEmpty) {
    for (final o in Occasion.values) {
      if (titles.contains(o.label.toLowerCase())) result.add(o);
    }
  }
  final md = day.month * 100 + day.day;
  final key = day.year * 10000 + md;
  if (CivilCalendar.supported(day)) {
    final bs = CivilCalendar.bs.parts(day);
    switch (bs.month * 100 + bs.day) {
      case 101:
        result.add(Occasion.nepal);
      case 915:
        result.add(Occasion.tamu);
      case 1001:
        result.add(Occasion.maghi);
      default:
        if (bs.month == 12 && bs.day == CivilCalendar.bs.length(bs.year, 12)) {
          result.add(Occasion.bisket);
        }
    }
  }
  result.addAll(updates);
  // Show the Christmas scene first if Hanukkah starts on December 25.
  if (md == 1225) result.add(Occasion.christmas);
  for (final (start, end, o) in _windows) {
    if (key >= start && key <= end) result.add(o);
  }
  if (_fixed[md] case final fixed?) result.add(fixed);
  if (day.month == 11 &&
      day.weekday == DateTime.thursday &&
      day.day >= 22 &&
      day.day <= 28) {
    result.add(Occasion.thanksgiving);
  }
  if (day.month >= 2 && day.month <= 4) {
    switch (daysBetween(day, _easter(day.year))) {
      case 0:
        result.add(Occasion.easter);
      case 47:
        result.add(Occasion.carnival);
    }
  }
  return result.toList(growable: false);
}

Occasion? occasionFor(DateTime day, {Iterable<String> events = const []}) =>
    occasionsFor(day, events: events).firstOrNull;
