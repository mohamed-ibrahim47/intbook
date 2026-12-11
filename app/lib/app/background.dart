import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import 'fill_lease.dart';
import 'services.dart';

const refillTask = 'intbook.refill';

/// One background pass: map and write ahead while the phone charges on Wi-Fi (design §5.6).
/// Never throws and always reports success, so WorkManager keeps the 6 h schedule instead of
/// retrying a failure in a tight backoff loop; the next run picks up where this one stopped.
Future<bool> runRefill(Future<AppServices> Function() open) async {
  try {
    final services = await open();
    final filler = await services.filler();
    if (filler == null) return true;
    final lease = FillLease(services.repo);
    if (!await lease.acquire('background', services.now())) return true; // the app is filling
    try {
      final r = await filler.fill();
      debugPrint('intbook refill: wrote ${r.written}, dropped ${r.dropped}, errors ${r.errors.length}');
    } finally {
      await lease.release('background');
    }
  } on Object catch (e) {
    // Only the error type: messages from HTTP clients can echo request URLs.
    debugPrint('intbook refill failed: ${e.runtimeType}');
  }
  return true;
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, _) => task == refillTask ? runRefill(AppServices.open) : Future.value(true));
}

Future<void> scheduleRefill() async {
  await Workmanager().initialize(callbackDispatcher);
  await Workmanager().registerPeriodicTask(
    refillTask,
    refillTask,
    frequency: const Duration(hours: 6),
    constraints: Constraints(networkType: NetworkType.unmetered, requiresCharging: true),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}
