import 'dart:io';

import 'package:home_widget/home_widget.dart';

import '../net/wire.dart';

/// The "Time together" home screen widget (Android): days together in big
/// Doto numbers, and "X years Y days" under them.
///
/// August only hands it the day it counts from (and the theme's ink);
/// `TogetherWidget.kt` counts and draws, and redraws itself each midnight,
/// so it stays right with August closed.
abstract final class TogetherWidget {
  static const provider = 'com.rd6260.august.TogetherWidget';

  static bool get supported => Platform.isAndroid;

  /// What was handed over last, so an unchanged one isn't sent again.
  static String? _sent;

  /// Shows days together since [since] (null: not paired, so nothing to
  /// count), light or dark as the shared theme is.
  static Future<void> show({
    required DateTime? since,
    required bool light,
  }) async {
    if (!supported) return;
    final day = since == null ? null : TogetherEnvelope.togetherDay(since);
    final said = '$day|$light';
    if (said == _sent) return;
    try {
      await HomeWidget.saveWidgetData<String>('together_since', day);
      await HomeWidget.saveWidgetData<bool>('together_light', light);
      await HomeWidget.updateWidget(qualifiedAndroidName: provider);
      _sent = said;
    } on Object {
      // No widget plugin here (tests): next change.
    }
  }

  /// Asks the launcher to add the widget (Android 8+, most launchers).
  static Future<void> add() async {
    if (!supported) return;
    try {
      await HomeWidget.requestPinWidget(qualifiedAndroidName: provider);
    } on Object {
      // The launcher can't: they add it from the widget list instead.
    }
  }
}
