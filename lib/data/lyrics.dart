/// A song's synced lyrics: each line with when it starts (LRC).
class Lyrics {
  const Lyrics(this.lines);

  /// Oldest first, by [LyricLine.at].
  final List<LyricLine> lines;

  /// Reads LRC ("[01:23.45] a line"; a line may carry several times).
  /// Lines with no time are skipped; empty ones stay, as pauses.
  factory Lyrics.parse(String lrc) {
    final stamp = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');
    final lines = <LyricLine>[];
    for (final raw in lrc.split('\n')) {
      final times = stamp.allMatches(raw).toList();
      if (times.isEmpty) continue;
      final text = raw.substring(times.last.end).trim();
      for (final t in times) {
        final ms = (int.parse(t[1]!) * 60000 + double.parse(t[2]!) * 1000)
            .round();
        lines.add(LyricLine(Duration(milliseconds: ms), text));
      }
    }
    lines.sort((a, b) => a.at.compareTo(b.at));
    return Lyrics(lines);
  }

  /// The line playing at [t]: the last to start by then (-1 before the
  /// first).
  int indexAt(Duration t) {
    var lo = 0;
    var hi = lines.length - 1;
    var found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].at <= t) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }
}

class LyricLine {
  const LyricLine(this.at, this.text);

  final Duration at;

  /// Empty for a pause between lines.
  final String text;
}
