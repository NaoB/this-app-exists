import 'dart:async';
import 'dart:io';
import 'dart:math' show sqrt;

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../../harness/app_storage.dart';
import '../../harness/background_work.dart';
import 'chan_api.dart';
import 'gallery.dart';
import 'models.dart';
import 'saved_thread.dart';

/// Progress of a "download all" to the gallery.
class GalleryJob {
  GalleryJob(this.total);

  final int total;
  int done = 0;
  int failed = 0;
  bool cancelled = false;
  bool finished = false;
  String? error;
}

/// Saved threads, downloads and settings, shared by every page so that
/// downloads continue when a page is closed.
class ChanSession extends ChangeNotifier {
  ChanSession({
    required this.api,
    required this.gallery,
    required this.savedDir,
    required this.tempDir,
  });

  factory ChanSession.phone() => ChanSession(
        api: HttpChanApi(),
        gallery: PhoneGallery(),
        savedDir: () async {
          // Android's no_backup folder: hundreds of MB of images must not go
          // to (and break) the phone's cloud backup.
          final files = await getApplicationSupportDirectory();
          return Directory('${files.parent.path}/no_backup/$appId/saved');
        },
        tempDir: () async =>
            Directory('${(await getTemporaryDirectory()).path}/$appId'),
      );

  static const appId = 'chan_explorer';
  static const _parallel = 3;

  final ChanApi api;
  final Gallery gallery;
  final Future<Directory> Function() savedDir;
  final Future<Directory> Function() tempDir;
  final _storage = AppStorage(appId);

  final _saved = <String, SavedThread>{};
  final _jobs = <String, GalleryJob>{};
  final _inGallery = <String>{};
  final _savingToGallery = <String>{};
  int _working = 0;

  bool showAdult = false;

  /// Videos start muted; unmuting one keeps the sound on for the next ones.
  bool muted = true;

  Future<void>? _ready;

  /// Loads settings and saved threads, then finishes interrupted saves.
  Future<void> init() => _ready ??= _init();

  Future<void> _init() async {
    showAdult = await _storage.getBool('showAdult') ?? false;
    final downloaded = await _storage.getString('inGallery') ?? '';
    _inGallery.addAll(downloaded.split(',').where((k) => k.isNotEmpty));
    // Leftovers of downloads interrupted by closing the app.
    final temp = await tempDir();
    if (await temp.exists()) await temp.delete(recursive: true);
    final root = await savedDir();
    if (await root.exists()) {
      await for (final entry in root.list()) {
        if (entry is! Directory) continue;
        final thread = await SavedThread.read(entry);
        if (thread != null) _saved[thread.info.key] = thread;
      }
    }
    notifyListeners();
    for (final thread in _saved.values.toList()) {
      if (!thread.complete) unawaited(_fill(thread));
    }
  }

  void setShowAdult(bool value) {
    showAdult = value;
    notifyListeners();
    unawaited(_storage.setBool('showAdult', value));
  }

  void setMuted(bool value) {
    muted = value;
    notifyListeners();
  }

  // ---- Images ----

  SavedThread? _ownerOf(ChanMedia m, {required bool thumb}) {
    for (final t in _saved.values) {
      if (t.info.board == m.board && t.has(m, thumb: thumb)) return t;
    }
    return null;
  }

  /// The copy of [m] on this phone, if its thread is saved.
  File? localFile(ChanMedia m, {bool thumb = false}) =>
      _ownerOf(m, thumb: thumb)?.file(m, thumb: thumb);

  ImageProvider thumbnail(ChanMedia m) {
    final file = localFile(m, thumb: true) ?? (m.isVideo ? null : localFile(m));
    return file == null ? NetworkImage(m.thumbUrl) : FileImage(file);
  }

  /// Full-size image. Huge ones are reduced to what a phone can hold in
  /// memory and still zoom into.
  ImageProvider fullImage(ChanMedia m) {
    final file = localFile(m);
    final ImageProvider image =
        file == null ? NetworkImage(m.url) : FileImage(file);
    final target = decodeSize(m.width, m.height);
    return target == null
        ? image
        : ResizeImage(image, width: target.$1, height: target.$2);
  }

  // ---- Saved threads ----

  /// Most recently saved first.
  List<SavedThread> get saved => _saved.values.toList()
    ..sort((a, b) => b.savedAt.compareTo(a.savedAt));

  SavedThread? savedThread(String key) => _saved[key];

  int get savedBytes => _saved.values.fold(0, (sum, t) => sum + t.bytes);

  Future<void> save(ThreadContent content) async {
    await init();
    if (_saved.containsKey(content.info.key)) return;
    final info = content.info;
    final root = await savedDir();
    final thread = SavedThread(
      dir: Directory('${root.path}/${info.board}_${info.no}'),
      info: info,
      media: const [],
    )..merge(content);
    _saved[info.key] = thread;
    notifyListeners();
    await _fill(thread);
  }

  Future<void> deleteSaved(String key) async {
    final thread = _saved.remove(key);
    if (thread == null) return;
    thread.deleted = true;
    notifyListeners();
    // A running download notices `deleted` and removes the folder itself.
    if (!thread.downloading) await _removeFolder(thread);
  }

  Future<void> _removeFolder(SavedThread thread) async {
    if (await thread.dir.exists()) await thread.dir.delete(recursive: true);
  }

  /// Looks for new images in a saved thread. Throws if 4chan is unreachable.
  Future<void> refreshSaved(String key) async {
    final thread = _saved[key];
    if (thread == null) return;
    if (thread.status != SavedStatus.gone) {
      try {
        thread.merge(await api.thread(thread.info.board, thread.info.no));
      } on ChanNotFound {
        thread.status = SavedStatus.gone;
      }
      if (thread.deleted) return;
      notifyListeners();
    }
    unawaited(_fill(thread));
  }

  /// Updates the board's saved threads after its [catalog] was loaded.
  Future<void> syncBoard(String board, List<ChanThread> catalog) async {
    final live = {for (final t in catalog) t.key: t};
    for (final thread in saved) {
      if (thread.info.board != board || thread.status != SavedStatus.live) {
        continue;
      }
      final current = live[thread.info.key];
      if (current != null && current.imageCount == thread.info.imageCount) {
        continue;
      }
      try {
        await refreshSaved(thread.info.key);
      } catch (_) {
        // Offline or 4chan is down: tried again next time.
        return;
      }
    }
  }

  void retrySave(String key) {
    final thread = _saved[key];
    if (thread != null) unawaited(_fill(thread));
  }

  /// Downloads what is missing: thumbnails first, then full-size files.
  Future<void> _fill(SavedThread thread) async {
    if (thread.downloading || thread.deleted) return;
    thread
      ..downloading = true
      ..failed = 0
      ..error = null;
    _startWork();
    try {
      await thread.write();
      // Loops because a refresh can add images meanwhile.
      final tried = <String>{};
      while (!thread.deleted && thread.error == null) {
        final todo = [
          for (final thumb in [true, false])
            for (final m in thread.media)
              if (!thread.has(m, thumb: thumb) &&
                  !thread.missing.contains(m.tim) &&
                  tried.add('$thumb${m.tim}'))
                (m, thumb),
        ];
        if (todo.isEmpty) break;
        await _parallelEach(
          todo,
          (item) => _fetch(thread, item.$1, thumb: item.$2),
          stop: () => thread.deleted || thread.error != null,
        );
      }
      await thread.write();
    } on FileSystemException {
      thread.error = _storageError;
    } finally {
      thread.downloading = false;
      if (thread.deleted) await _removeFolder(thread);
      _endWork();
    }
  }

  static const _storageError = 'Could not write to your phone. Is it full?';

  Future<void> _fetch(SavedThread thread, ChanMedia m,
      {required bool thumb}) async {
    final file = thread.file(m, thumb: thumb);
    try {
      await _withRetry(() => api.download(m, file, thumb: thumb));
      thread.files[SavedThread.fileName(m, thumb: thumb)] = await file.length();
    } on ChanNotFound {
      if (!thumb) thread.missing.add(m.tim);
    } on FileSystemException {
      thread.error = _storageError;
    } catch (_) {
      if (!thumb) thread.failed++;
    }
    notifyListeners();
  }

  // ---- Gallery ----

  bool inGallery(ChanMedia m) => _inGallery.contains(m.key);
  bool savingToGallery(ChanMedia m) => _savingToGallery.contains(m.key);
  GalleryJob? galleryJob(String threadKey) => _jobs[threadKey];

  /// Saves one file to the gallery, even if it was saved before.
  Future<void> downloadToGallery(ChanMedia m) async {
    await init();
    if (!_savingToGallery.add(m.key)) return;
    _startWork();
    try {
      await _toGallery(m);
      await _rememberGallery();
    } finally {
      _savingToGallery.remove(m.key);
      _endWork();
    }
  }

  /// Saves [media] to the gallery, with progress in [galleryJob].
  Future<void> downloadAll(String threadKey, List<ChanMedia> media) async {
    await init();
    final running = _jobs[threadKey];
    if (running != null && !running.finished) return;
    final job = _jobs[threadKey] = GalleryJob(media.length);
    _startWork();
    try {
      await _parallelEach(media, (m) async {
        try {
          await _toGallery(m);
          job.done++;
          if (job.done % 10 == 0) await _rememberGallery();
        } on GalleryBlocked catch (e) {
          job.error = e.message;
        } on FileSystemException {
          job.error = _storageError;
        } catch (_) {
          job.failed++;
        }
        notifyListeners();
      }, stop: () => job.cancelled || job.error != null);
      await _rememberGallery();
    } finally {
      job.finished = true;
      if (job.cancelled) _jobs.remove(threadKey);
      _endWork();
    }
  }

  /// Cancels a running "download all", or dismisses a finished one.
  void clearGalleryJob(String threadKey) {
    final job = _jobs[threadKey];
    if (job == null) return;
    job.cancelled = true;
    if (job.finished) _jobs.remove(threadKey);
    notifyListeners();
  }

  int _tempId = 0;

  Future<void> _toGallery(ChanMedia m) async {
    // Own folder per file: the file's name is the one the gallery shows.
    final folder = Directory('${(await tempDir()).path}/${_tempId++}');
    await folder.create(recursive: true);
    try {
      final file = File('${folder.path}/${m.galleryName}');
      final local = localFile(m);
      if (local != null) {
        await local.copy(file.path);
      } else {
        await _withRetry(() => api.download(m, file));
      }
      await gallery.save(file, video: m.isVideo);
      _inGallery.add(m.key);
    } finally {
      await folder.delete(recursive: true);
    }
  }

  Future<void> _rememberGallery() =>
      _storage.setString('inGallery', _inGallery.join(','));

  // ---- Helpers ----

  /// While something downloads, Back on the home screen minimizes the app
  /// instead of closing it.
  void _startWork() {
    _working++;
    setBackgroundWork(appId, active: true);
    notifyListeners();
  }

  void _endWork() {
    _working--;
    if (_working == 0) setBackgroundWork(appId, active: false);
    notifyListeners();
  }

  /// Retries once on network trouble, not on errors that would repeat.
  Future<void> _withRetry(Future<void> Function() action) async {
    try {
      await action();
    } on ChanNotFound {
      rethrow;
    } on FileSystemException {
      rethrow;
    } catch (_) {
      await action();
    }
  }

  Future<void> _parallelEach<T>(
    List<T> items,
    Future<void> Function(T) action, {
    required bool Function() stop,
  }) async {
    var next = 0;
    Future<void> worker() async {
      while (next < items.length && !stop()) {
        await action(items[next++]);
      }
    }

    await Future.wait([for (var i = 0; i < _parallel; i++) worker()]);
  }
}

/// Size to decode a [width] x [height] image at, or null to keep it as is.
/// Limits memory (8 megapixels) and stays under GPU texture limits.
(int, int)? decodeSize(int width, int height) {
  const maxPixels = 8000000;
  const maxSide = 8192;
  if (width <= 0 || height <= 0) return null;
  var scale = 1.0;
  final pixels = width * height;
  if (pixels > maxPixels) scale = sqrt(maxPixels / pixels);
  final longest = width > height ? width : height;
  if (longest * scale > maxSide) scale = maxSide / longest;
  if (scale == 1) return null;
  int side(int value) => (value * scale).floor().clamp(1, maxSide);
  return (side(width), side(height));
}
