enum CommunityPostAgeUnit { today, day, week, month, year }

({CommunityPostAgeUnit unit, int count}) communityPostAge(
  DateTime createdAt,
  DateTime now,
) {
  final posted = createdAt.toLocal();
  final current = now.toLocal();
  // Compare local calendar dates without changing a day's length at DST.
  final days = DateTime.utc(
    current.year,
    current.month,
    current.day,
  ).difference(DateTime.utc(posted.year, posted.month, posted.day)).inDays;
  if (days <= 0) return (unit: CommunityPostAgeUnit.today, count: 0);
  if (days < 7) return (unit: CommunityPostAgeUnit.day, count: days);
  if (days < 28) return (unit: CommunityPostAgeUnit.week, count: days ~/ 7);

  final lastDayOfCurrentMonth = DateTime.utc(
    current.year,
    current.month + 1,
    0,
  ).day;
  final anniversaryDay = posted.day.clamp(1, lastDayOfCurrentMonth);
  final months =
      (current.year - posted.year) * 12 +
      current.month -
      posted.month -
      (current.day < anniversaryDay ? 1 : 0);
  if (months < 12) {
    return (unit: CommunityPostAgeUnit.month, count: months < 1 ? 1 : months);
  }
  return (unit: CommunityPostAgeUnit.year, count: months ~/ 12);
}

// Compact units are age-formatting data rather than standalone UI copy.
const _postAgeUnits = <String, (String, String, String, String)>{
  'en': ('d', 'w', 'mo', 'y'),
  'ar': (' يوم', ' أسبوع', ' شهر', ' سنة'),
  'fr': (' j', ' sem.', ' mois', ' a'),
  'es': (' d', ' sem.', ' m', ' a'),
  'tr': (' gün', ' hf.', ' ay', ' yıl'),
  'de': (' T.', ' Wo.', ' Mon.', ' J.'),
  'it': (' g', ' sett.', ' mesi', ' a'),
  'pt-br': (' d', ' sem.', ' m', ' a'),
  'pt-pt': (' d', ' sem.', ' m', ' a'),
  'ur': (' دن', ' ہفتے', ' ماہ', ' سال'),
  'fa': (' روز', ' هفته', ' ماه', ' سال'),
  'hi': (' दिन', ' हफ़्ते', ' माह', ' वर्ष'),
  'id': (' hr', ' mgg', ' bln', ' thn'),
  'ms': (' hr', ' mgg', ' bln', ' thn'),
  'ja': ('日', '週', 'か月', '年'),
  'ko': ('일', '주', '개월', '년'),
  'zh-hans': ('天', '周', '个月', '年'),
  'zh-hant': ('天', '週', '個月', '年'),
  'ru': (' дн.', ' нед.', ' мес.', ' г.'),
  'bn': (' দিন', ' সপ্তাহ', ' মাস', ' বছর'),
  'vi': (' ngày', ' tuần', ' thg', ' năm'),
  'th': (' วัน', ' สัปดาห์', ' เดือน', ' ปี'),
  'pl': (' d.', ' tyg.', ' mies.', ' l.'),
  'nl': (' d', ' w', ' mnd', ' j'),
  'uk': (' дн.', ' тиж.', ' міс.', ' р.'),
};

String communityPostAgeSuffix(CommunityPostAgeUnit unit, String localeTag) {
  final units =
      _postAgeUnits[localeTag.replaceAll('_', '-').toLowerCase()] ??
      _postAgeUnits['en']!;
  return switch (unit) {
    CommunityPostAgeUnit.today => '',
    CommunityPostAgeUnit.day => units.$1,
    CommunityPostAgeUnit.week => units.$2,
    CommunityPostAgeUnit.month => units.$3,
    CommunityPostAgeUnit.year => units.$4,
  };
}
