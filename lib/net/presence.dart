import 'dart:async';

import '../data/repositories.dart';
import 'api.dart';

/// The partner's presence as the server reports it ([LivePresence]), made
/// into [PresenceChanged] events. "Here" lasts 12 s past when the server
/// last heard from them unless they beat again: a phone that loses signal
/// never says goodbye, so this is what turns it into "last seen" then.
class TheirPresence {
  TheirPresence(this.emit);

  final void Function(PresenceChanged e) emit;

  /// How long "here" holds without word from them.
  static const holds = Duration(seconds: 12);

  Timer? _ends;

  void update(LivePresence p) {
    _ends?.cancel();
    if (p.hidden) {
      emit(const PresenceChanged(here: false, hidden: true));
      return;
    }
    // When the server last heard from them, on this phone's clock.
    final heard = p.age == null
        ? null
        : DateTime.now().subtract(Duration(milliseconds: p.age!));
    if (p.here && heard != null) {
      final left = holds - DateTime.now().difference(heard);
      if (left <= Duration.zero) {
        emit(PresenceChanged(here: false, lastSeen: heard));
        return;
      }
      emit(PresenceChanged(here: true, lastSeen: heard));
      _ends = Timer(
        left,
        () => emit(PresenceChanged(here: false, lastSeen: heard)),
      );
      return;
    }
    emit(PresenceChanged(here: false, lastSeen: heard));
  }

  void dispose() => _ends?.cancel();
}
