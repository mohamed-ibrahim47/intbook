import '../data/repository.dart';
import 'pacific_time.dart';
import 'provider.dart';

enum Purpose { map, posts }

/// Key of the quota window containing [nowUtc]: its starting Pacific midnight, as UTC ISO text.
String windowKey(DateTime nowUtc) => previousPacificMidnight(nowUtc).toIso8601String();

/// Keeps a provider inside its free daily request limits. The map pass may use only [mapShare]
/// of a model's limit so the feed keeps flowing. Models without a limit are never refused.
class QuotaPlanner {
  QuotaPlanner(
    this.repo, {
    required this.provider,
    required this.dailyRequests,
    this.mapShare = 0.6,
    DateTime Function() now = DateTime.now,
  }) : _now = now; // ignore: prefer_initializing_formals (public name `now`, private field)

  final Repository repo;
  final String provider;
  final Map<String, int> dailyRequests;
  final double mapShare;
  final DateTime Function() _now;

  DateTime get _utc => _now().toUtc();
  String get _window => windowKey(_utc);
  String _exhaustedKey(String model) => 'exhausted:$provider:$model';

  Future<int> requestsToday(String model) async => (await repo.usage(provider, model, _window)).requests;

  Future<bool> canSpend(String model, Purpose p) async {
    if (await repo.setting(_exhaustedKey(model)) == _window) return false;
    final limit = dailyRequests[model];
    if (limit == null) return true;
    final used = await requestsToday(model);
    return p == Purpose.map ? used < (limit * mapShare).floor() : used < limit;
  }

  Future<void> record(AiResponse r) => repo.addUsage(provider, r.model, _window,
      inputTokens: r.inputTokens, outputTokens: r.outputTokens);

  /// The service said the day's quota is gone, whatever our own count says.
  Future<void> markExhausted(String model) => repo.setSetting(_exhaustedKey(model), _window);

  DateTime nextReset() => nextPacificMidnight(_utc);
}
