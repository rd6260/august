import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/lyrics.dart';
import '../data/models.dart';
import '../data/repositories.dart';

/// Synced lyrics from LRCLIB (lrclib.net, free and open): searched by the
/// song's title, cleaned of YouTube's extras, and its artist; the match
/// with synced lyrics closest in length wins.
class LrclibLyrics implements LyricsRepository {
  LrclibLyrics({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  final _found = <String, Lyrics?>{};

  static const _base = 'https://lrclib.net/api/search';

  @override
  Future<Lyrics?> find(Song s) async {
    if (_found.containsKey(s.videoId)) return _found[s.videoId];
    final title = clean(s.title);
    final artist = s.artist.replaceAll(RegExp(r'\s*-\s*Topic$'), '').trim();
    Lyrics? best;
    for (final q in [
      {'track_name': title, 'artist_name': artist},
      {'q': '$title $artist'},
      {'q': title},
    ]) {
      best = await _search(q, s.length);
      if (best != null) break;
    }
    return _found[s.videoId] = best;
  }

  Future<Lyrics?> _search(Map<String, String> q, Duration length) async {
    try {
      final res = await _http
          .get(
            Uri.parse(_base).replace(queryParameters: q),
            // LRCLIB asks clients to say who they are.
            headers: {'user-agent': 'August (lyrics for song clips)'},
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final list = jsonDecode(res.body) as List;
      Map<String, Object?>? pick;
      var off = 1 << 30;
      for (final e in list) {
        final j = (e as Map).cast<String, Object?>();
        if (j['syncedLyrics'] is! String) continue;
        final d = ((j['duration'] as num?)?.toDouble() ?? 0) * 1000;
        final o = (d - length.inMilliseconds).abs().round();
        // A different song altogether if it's far off in length.
        if (length > Duration.zero && o > 20000) continue;
        if (o < off) {
          off = o;
          pick = j;
        }
      }
      if (pick == null) return null;
      final lyrics = Lyrics.parse(pick['syncedLyrics']! as String);
      return lyrics.lines.isEmpty ? null : lyrics;
    } on Object {
      return null;
    }
  }

  /// A YouTube title without what isn't the song's name: "(Official
  /// Video)", "[Lyrics]", "ft. …", "| Album", "Artist - " in front.
  static String clean(String title) {
    var t = title;
    t = t.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
    t = t.split(RegExp(r'\s[|｜]\s')).first;
    t = t.replaceAll(
      RegExp(r'\s(ft\.?|feat\.?|featuring)\s.*$', caseSensitive: false),
      '',
    );
    // "Artist - Song": the song.
    final dash = t.split(RegExp(r'\s[-–—]\s'));
    if (dash.length > 1) t = dash.sublist(1).join(' ');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
