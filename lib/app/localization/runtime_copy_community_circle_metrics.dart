import 'package:intl/intl.dart';

import 'bil_locale_policy.dart';

enum CommunityCircleMetric { members, posts }

abstract final class CommunityCircleMetricCopy {
  static String label(
    int count,
    String languageTag,
    CommunityCircleMetric metric,
  ) {
    final tag = BilLocalePolicy.canonicalSupportedTag(languageTag) ?? 'en';
    final locale = tag.replaceAll('-', '_');
    final row = _rows[tag]!;
    final forms = switch (metric) {
      CommunityCircleMetric.members => row.members,
      CommunityCircleMetric.posts => row.posts,
    };
    final text = Intl.pluralLogic(
      count,
      locale: locale,
      one: forms.one,
      two: forms.two,
      few: forms.few,
      many: forms.many,
      other: forms.other,
    );
    return text.replaceAll(
      '{n}',
      NumberFormat.decimalPattern(locale).format(count),
    );
  }

  static bool get coversSupportedLocales =>
      _rows.keys.toSet().containsAll(BilLocalePolicy.productionTags) &&
      BilLocalePolicy.productionTags.containsAll(_rows.keys);

  static const _portuguese = (
    members: _Forms('{n} membros', one: '{n} membro'),
    posts: _Forms('{n} publicações', one: '{n} publicação'),
  );

  static const _rows = <String, ({_Forms members, _Forms posts})>{
    'ar': (
      members: _Forms(
        '{n} عضو',
        one: 'عضو واحد',
        two: 'عضوان',
        few: '{n} أعضاء',
        many: '{n} عضوًا',
      ),
      posts: _Forms(
        '{n} منشور',
        one: 'منشور واحد',
        two: 'منشوران',
        few: '{n} منشورات',
        many: '{n} منشورًا',
      ),
    ),
    'en': (
      members: _Forms('{n} members', one: '{n} member'),
      posts: _Forms('{n} posts', one: '{n} post'),
    ),
    'fr': (
      members: _Forms('{n} membres', one: '{n} membre'),
      posts: _Forms('{n} publications', one: '{n} publication'),
    ),
    'es': (
      members: _Forms('{n} miembros', one: '{n} miembro'),
      posts: _Forms('{n} publicaciones', one: '{n} publicación'),
    ),
    'tr': (members: _Forms('{n} üye'), posts: _Forms('{n} gönderi')),
    'de': (
      members: _Forms('{n} Mitglieder', one: '{n} Mitglied'),
      posts: _Forms('{n} Beiträge', one: '{n} Beitrag'),
    ),
    'it': (
      members: _Forms('{n} membri', one: '{n} membro'),
      posts: _Forms('{n} post'),
    ),
    'pt-BR': _portuguese,
    'pt-PT': _portuguese,
    'ur': (
      members: _Forms('{n} اراکین', one: '{n} رکن'),
      posts: _Forms('{n} پوسٹس', one: '{n} پوسٹ'),
    ),
    'fa': (members: _Forms('{n} عضو'), posts: _Forms('{n} پست')),
    'hi': (members: _Forms('{n} सदस्य'), posts: _Forms('{n} पोस्ट')),
    'id': (members: _Forms('{n} anggota'), posts: _Forms('{n} postingan')),
    'ms': (members: _Forms('{n} ahli'), posts: _Forms('{n} siaran')),
    'ja': (members: _Forms('{n}人のメンバー'), posts: _Forms('{n}件の投稿')),
    'ko': (members: _Forms('멤버 {n}명'), posts: _Forms('게시물 {n}개')),
    'zh-Hans': (members: _Forms('{n} 位成员'), posts: _Forms('{n} 篇帖子')),
    'zh-Hant': (members: _Forms('{n} 位成員'), posts: _Forms('{n} 篇貼文')),
    'ru': (
      members: _Forms(
        '{n} участников',
        one: '{n} участник',
        few: '{n} участника',
      ),
      posts: _Forms(
        '{n} публикаций',
        one: '{n} публикация',
        few: '{n} публикации',
      ),
    ),
    'bn': (members: _Forms('{n} জন সদস্য'), posts: _Forms('{n}টি পোস্ট')),
    'vi': (members: _Forms('{n} thành viên'), posts: _Forms('{n} bài viết')),
    'th': (members: _Forms('สมาชิก {n} คน'), posts: _Forms('โพสต์ {n} รายการ')),
    'pl': (
      members: _Forms('{n} członków', one: '{n} członek'),
      posts: _Forms('{n} postów', one: '{n} post', few: '{n} posty'),
    ),
    'nl': (
      members: _Forms('{n} leden', one: '{n} lid'),
      posts: _Forms('{n} berichten', one: '{n} bericht'),
    ),
    'uk': (
      members: _Forms('{n} учасників', one: '{n} учасник', few: '{n} учасники'),
      posts: _Forms('{n} дописів', one: '{n} допис', few: '{n} дописи'),
    ),
  };
}

class _Forms {
  const _Forms(this.other, {this.one, this.two, this.few, this.many});

  final String other;
  final String? one;
  final String? two;
  final String? few;
  final String? many;
}
