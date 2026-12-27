import '../core/concept_map.dart';
import '../core/feed_pack.dart';
import '../core/post.dart';
import '../core/text_unit.dart';
import '../data/repository.dart';
import 'json_call.dart';
import 'language.dart';
import 'post_writer.dart';
import 'prompts.dart';
import 'provider.dart';

const moreTask = 'write_more';

/// The angles each follow-up round asks for. One round of one concept is up to three posts.
const moreAngles = [
  ['example', 'pitfall', 'why'],
  ['compare', 'recall', 'steps'],
  ['deep_dive', 'scenario', 'summary'],
];

/// What the card's badge says for each angle.
const angleLabels = {
  'example': 'Example',
  'pitfall': 'Watch out',
  'why': 'Why it matters',
  'compare': 'Compare',
  'recall': 'Think first',
  'steps': 'Step by step',
  'deep_dive': 'Deeper',
  'scenario': 'At work',
  'summary': 'Cheat sheet',
};

/// Follow-up posts for a concept that already has its lesson.
class MoreJob {
  const MoreJob({required this.concept, required this.angles, this.reel = false, this.flagNote, this.flaggedText});

  final Concept concept;
  final List<String> angles;
  final bool reel;

  /// "⚠ This is wrong": the reader's note and the flagged version's text (regeneration).
  final String? flagNote;
  final String? flaggedText;
}

/// Writes several posts per concept in one request, each from its own angle. They pass the same
/// quote check as lessons; one that fails is left out (its concept already has a lesson, so a second
/// request is not worth the quota).
class MoreWriter {
  MoreWriter({required this.provider, required this.prompts, required this.repo, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;
  final DateTime Function() _now;

  Future<List<Post>> write(List<MoreJob> jobs, {bool save = true}) async {
    if (jobs.isEmpty) return const [];
    final sent = await unitsFor(repo, [for (final j in jobs) j.concept]);
    final language = await postLanguage(repo);
    final items = await completeParsed(provider, await _request(jobs, sent, language), itemsByConcept);

    // Angle by angle, not concept by concept: neighbours in the feed are then about different concepts.
    final byAngle = <int, List<Post Function(DateTime at)>>{};
    for (final j in jobs) {
      final item = items[j.concept.id];
      if (item == null) continue;
      final units = sent[j.concept.id]!;
      final used = <String>{};
      for (final raw in item['posts'] is List ? item['posts'] as List : const []) {
        if (raw is! Map) continue;
        final angle = raw['angle'];
        if (angle is! String || !j.angles.contains(angle) || used.contains(angle)) continue;
        final make = await _post(j.concept, angle, raw, units, language);
        if (make == null) continue;
        used.add(angle);
        (byAngle[j.angles.indexOf(angle)] ??= []).add(make);
      }
      if (j.reel && item['reel'] is Map) {
        final make = await _reel(j.concept, item['reel'] as Map, units, language);
        if (make != null) (byAngle[j.angles.length] ??= []).add(make);
      }
    }
    final base = _now().toUtc();
    var n = 0;
    final posts = [
      for (final k in byAngle.keys.toList()..sort())
        for (final make in byAngle[k]!) make(base.add(Duration(microseconds: n++)))
    ];
    if (save) await repo.savePosts(posts);
    return posts;
  }

  Future<AiRequest> _request(List<MoreJob> jobs, Map<String, List<TextUnit>> sent, String language) async {
    final b = StringBuffer(languageLine(language))..write('CONCEPTS\n');
    for (final j in jobs) {
      final c = j.concept;
      final titles = (await repo.postTitles(c.id)).where((t) => t.isNotEmpty).join('; ');
      b.writeln('- ${c.id} | ${c.name} | ${c.summary} | units: ${sent[c.id]!.map((u) => u.index).join(', ')} '
          '| angles: ${j.angles.join(', ')} | reel: ${j.reel ? 'yes' : 'no'} | already posted: $titles');
    }
    for (final j in jobs.where((j) => j.flagNote != null)) {
      b
        ..writeln('\nFLAGGED\n- ${j.concept.id}: the reader says the previous version was wrong: "${j.flagNote}"')
        ..writeln('  previous version: ${j.flaggedText ?? ''}')
        ..writeln('Rewrite it strictly from the units, replacing the previous version. Copy every quote character for character.');
    }
    b
      ..writeln()
      ..write(unitBlocks(sent));
    return AiRequest(task: moreTask, system: prompts.system(moreTask), user: b.toString(), schema: prompts.schema(moreTask), tier: ModelTier.writer);
  }

  Future<Post Function(DateTime)?> _post(Concept c, String angle, Map raw, List<TextUnit> sent, String language) async {
    final cites = await checkedCitations(repo, c, sent, raw['citations']);
    if (cites == null) return null;
    final List<Slide> slides;
    try {
      slides = [for (final s in (raw['slides'] is List ? raw['slides'] as List : const [])) if (s is Map) Slide.fromJson(s)];
    } on FeedPackError {
      return null;
    }
    final carousel = raw['kind'] == 'carousel' && slides.length >= 2;
    final title = raw['title'], body = raw['body'];
    // A carousel without its slides would be a title and one line: nothing to learn from.
    if (!carousel && (raw['kind'] == 'carousel' || body is! String || body.trim().isEmpty)) return null;
    final kind = carousel ? PostKind.carousel : PostKind.text;
    return (at) => Post(
          id: '${c.id}#${kind.name}#${at.microsecondsSinceEpoch}',
          conceptId: c.id,
          bookId: c.bookId,
          kind: kind,
          language: language,
          source: SourceLabel.book,
          citations: cites,
          title: title is String && title.trim().isNotEmpty ? title : c.name,
          body: body is String ? body : '',
          slides: carousel ? slides : const [],
          diagram: carousel ? null : postDiagram(raw['diagram']),
          angle: angle,
          createdAt: at,
        );
  }

  Future<Post Function(DateTime)?> _reel(Concept c, Map raw, List<TextUnit> sent, String language) async {
    final cites = await checkedCitations(repo, c, sent, raw['citations']);
    if (cites == null) return null;
    final List<ReelScene> scenes;
    try {
      scenes = [for (final s in (raw['scenes'] is List ? raw['scenes'] as List : const [])) if (s is Map) ReelScene.fromJson(s)];
    } on FeedPackError {
      return null;
    }
    if (scenes.isEmpty) return null;
    return (at) => Post(
          id: '${c.id}#reel#${at.microsecondsSinceEpoch}',
          conceptId: c.id,
          bookId: c.bookId,
          kind: PostKind.reel,
          language: language,
          source: SourceLabel.book,
          citations: cites,
          title: '${raw['title'] ?? c.name}',
          body: '',
          scenes: scenes,
          createdAt: at,
        );
  }
}
