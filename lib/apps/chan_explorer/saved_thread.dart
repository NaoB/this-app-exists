import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// `live`: may still get new images. `archived`: closed, disappearing soon.
/// `gone`: no longer on 4chan, only on this phone.
enum SavedStatus { live, archived, gone }

/// A thread kept on the phone: `thread.json`, plus every thumbnail
/// (`<tim>s.jpg`) and full-size file (`<tim><ext>`) in one folder.
class SavedThread {
  SavedThread({
    required this.dir,
    required this.info,
    required this.media,
    this.status = SavedStatus.live,
    Set<int>? missing,
    DateTime? savedAt,
  })  : missing = missing ?? {},
        savedAt = savedAt ?? DateTime.now();

  final Directory dir;
  final DateTime savedAt;
  ChanThread info;
  List<ChanMedia> media;
  SavedStatus status;

  /// Files that 4chan deleted before they could be saved.
  final Set<int> missing;

  /// Names of the complete files in [dir], with their size.
  final files = <String, int>{};

  bool downloading = false;
  bool deleted = false;
  int failed = 0;
  String? error;

  static String fileName(ChanMedia m, {bool thumb = false}) =>
      thumb ? '${m.tim}s.jpg' : '${m.tim}${m.ext}';

  File file(ChanMedia m, {bool thumb = false}) =>
      File('${dir.path}/${fileName(m, thumb: thumb)}');

  bool has(ChanMedia m, {bool thumb = false}) =>
      files.containsKey(fileName(m, thumb: thumb));

  int get bytes => files.values.fold(0, (a, b) => a + b);
  int get savedCount => media.where(has).length;
  int get wantedCount =>
      media.where((m) => !missing.contains(m.tim)).length;
  bool get complete =>
      media.every((m) => has(m) || missing.contains(m.tim));

  /// Adds images seen in [content]. Those deleted on 4chan are kept.
  void merge(ThreadContent content) {
    final known = {for (final m in media) m.tim};
    media = [
      ...media,
      ...content.media.where((m) => !known.contains(m.tim)),
    ]..sort((a, b) => a.tim.compareTo(b.tim));
    info = content.info;
    if (content.archived) status = SavedStatus.archived;
  }

  Future<void> write() async {
    if (deleted) return;
    await dir.create(recursive: true);
    // Written aside then renamed, so a crash never leaves half a file.
    final part = File('${dir.path}/thread.json.part');
    await part.writeAsString(jsonEncode({
      'info': info.toJson(),
      'media': [for (final m in media) m.toJson()],
      'status': status.name,
      'missing': missing.toList(),
      'savedAt': savedAt.millisecondsSinceEpoch,
    }));
    await part.rename('${dir.path}/thread.json');
  }

  /// Null if [dir] does not hold a readable saved thread.
  static Future<SavedThread?> read(Directory dir) async {
    try {
      final text = await File('${dir.path}/thread.json').readAsString();
      final json = jsonDecode(text) as Map<String, dynamic>;
      final info = ChanThread.fromJson(json['info'] as Map<String, dynamic>);
      final thread = SavedThread(
        dir: dir,
        info: info,
        media: (json['media'] as List)
            .cast<Map<String, dynamic>>()
            .map((m) => ChanMedia.fromPost(info.board, m))
            .nonNulls
            .toList(),
        status: SavedStatus.values.byName(json['status'] as String),
        missing: (json['missing'] as List).cast<int>().toSet(),
        savedAt: DateTime.fromMillisecondsSinceEpoch(json['savedAt'] as int),
      );
      await for (final entry in dir.list()) {
        final name = entry.uri.pathSegments.last;
        if (entry is File && name != 'thread.json' && !name.endsWith('.part')) {
          thread.files[name] = await entry.length();
        }
      }
      return thread;
    } catch (_) {
      return null;
    }
  }
}
