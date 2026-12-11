import 'package:flutter/widgets.dart';

import '../app/app_state.dart';

/// Hands the one AppState to every screen; widgets rebuild when it notifies.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
