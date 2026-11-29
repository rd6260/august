import 'package:flutter/services.dart';

import '../../core/theme/v_colors.dart';

/// What each moment says and does (DESIGN.md › Moment colours).
extension MomentCopy on VMoment {
  String get word => switch (this) {
    VMoment.missYou => 'MISS YOU',
    VMoment.angryPoke => 'ANGRY',
    VMoment.brokenHeart => 'HEARTBROKEN',
    _ => label.toUpperCase(),
  };

  String get back => switch (this) {
    VMoment.poke => 'Poke back',
    VMoment.hug => 'Hug back',
    VMoment.kiss => 'Kiss back',
    VMoment.missYou => 'Miss you too',
    VMoment.angryPoke => 'Send a kiss',
    VMoment.brokenHeart => 'Send a hug',
  };

  /// What the reply button sends: the same moment, except a broken heart
  /// gets a hug, and an angry poke a kiss.
  VMoment get reply => switch (this) {
    VMoment.brokenHeart => VMoment.hug,
    VMoment.angryPoke => VMoment.kiss,
    _ => this,
  };

  String get haptic => switch (this) {
    VMoment.poke => 'Two quick taps, like a finger on your shoulder',
    VMoment.hug => 'One long, soft vibration that swells and fades',
    VMoment.kiss => 'Short, short, then a little flutter',
    VMoment.missYou => 'A slow heartbeat: lub-dub, lub-dub',
    VMoment.angryPoke => 'Three hard jabs, one after another',
    VMoment.brokenHeart => 'One strong beat, then it falls apart',
  };

  /// The hearts that fly over the chat with it: warm, like its colour.
  List<String> get hearts => switch (this) {
    VMoment.poke => const ['💗', '✨', '❤️', '🩷'],
    VMoment.hug => const ['❤️', '💗', '💕', '🩷'],
    VMoment.kiss => const ['❤️', '💋', '💞', '💗'],
    VMoment.missYou => const ['🩷', '🤍', '💕', '❤️'],
    VMoment.angryPoke => const ['💢', '😤', '🔥', '💥'],
    VMoment.brokenHeart => const ['💔', '🥀', '😢', '🥺'],
  };

  /// "Shruti poked you", "You sent a hug" (B10).
  String row({required bool fromMe, required String partner}) {
    if (fromMe) {
      return switch (this) {
        VMoment.poke => 'You poked $partner',
        VMoment.hug => 'You sent a hug',
        VMoment.kiss => 'You sent a kiss',
        VMoment.missYou => 'You miss $partner',
        VMoment.angryPoke => 'You angrily poked $partner',
        VMoment.brokenHeart => 'You sent a broken heart',
      };
    }
    return switch (this) {
      VMoment.poke => '$partner poked you',
      VMoment.hug => '$partner sent a hug',
      VMoment.kiss => '$partner sent a kiss',
      VMoment.missYou => '$partner misses you',
      VMoment.angryPoke => '$partner angrily poked you',
      VMoment.brokenHeart => '$partner sent a broken heart',
    };
  }

  /// Plays the moment's vibration.
  Future<void> buzz() async {
    Future<void> wait(int ms) => Future.delayed(Duration(milliseconds: ms));
    switch (this) {
      case VMoment.poke:
        await HapticFeedback.mediumImpact();
        await wait(110);
        await HapticFeedback.mediumImpact();
      case VMoment.hug:
        for (final i in [0, 1, 2, 1, 0]) {
          await (i == 2
              ? HapticFeedback.heavyImpact()
              : i == 1
              ? HapticFeedback.mediumImpact()
              : HapticFeedback.lightImpact());
          await wait(120);
        }
      case VMoment.kiss:
        await HapticFeedback.mediumImpact();
        await wait(140);
        await HapticFeedback.mediumImpact();
        await wait(140);
        for (var i = 0; i < 3; i++) {
          await HapticFeedback.selectionClick();
          await wait(45);
        }
      case VMoment.angryPoke:
        for (var i = 0; i < 3; i++) {
          await HapticFeedback.heavyImpact();
          await wait(90);
        }
        await HapticFeedback.vibrate();
      case VMoment.brokenHeart:
        await HapticFeedback.heavyImpact();
        await wait(380);
        for (final gap in [140, 220, 320]) {
          await HapticFeedback.lightImpact();
          await wait(gap);
        }
      case VMoment.missYou:
        for (var i = 0; i < 2; i++) {
          await HapticFeedback.heavyImpact();
          await wait(160);
          await HapticFeedback.mediumImpact();
          await wait(520);
        }
    }
  }
}
