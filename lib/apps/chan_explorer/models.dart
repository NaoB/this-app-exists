/// Data read from the 4chan JSON API (https://github.com/4chan/4chan-API).
class ChanBoard {
  const ChanBoard({
    required this.id,
    required this.title,
    required this.worksafe,
  });

  final String id;
  final String title;
  final bool worksafe;
}

/// One picture or video posted in a thread.
class ChanMedia {
  const ChanMedia({
    required this.board,
    required this.tim,
    required this.ext,
    required this.width,
    required this.height,
    required this.size,
  });

  static const _videos = {'.webm', '.mp4'};
  static const _images = {'.jpg', '.jpeg', '.png', '.gif'};

  final String board;

  /// 4chan's unique file number.
  final int tim;
  final String ext;
  final int width;
  final int height;
  final int size;

  bool get isVideo => _videos.contains(ext);
  bool get isGif => ext == '.gif';

  String get key => '$board/$tim';
  String get url => 'https://i.4cdn.org/$board/$tim$ext';
  String get thumbUrl => 'https://i.4cdn.org/$board/${tim}s.jpg';

  /// Name given to the file in the phone's gallery.
  String get galleryName => '${board}_$tim$ext';

  /// The media attached to an API [post], or null if there is none that can
  /// be shown (no file, deleted file, PDF, Flash).
  static ChanMedia? fromPost(String board, Map<String, dynamic> post) {
    final tim = post['tim'];
    final ext = post['ext'];
    if (tim is! int || ext is! String || post['filedeleted'] == 1) return null;
    final lower = ext.toLowerCase();
    if (!_videos.contains(lower) && !_images.contains(lower)) return null;
    return ChanMedia(
      board: board,
      tim: tim,
      ext: lower,
      width: post['w'] as int? ?? 0,
      height: post['h'] as int? ?? 0,
      size: post['fsize'] as int? ?? 0,
    );
  }

  /// Same field names as the API, so [fromPost] reads it back.
  Map<String, dynamic> toJson() =>
      {'tim': tim, 'ext': ext, 'w': width, 'h': height, 'fsize': size};
}

/// A thread as shown in the catalog.
class ChanThread {
  const ChanThread({
    required this.board,
    required this.no,
    required this.title,
    required this.excerpt,
    required this.imageCount,
    this.cover,
  });

  final String board;
  final int no;

  /// Empty when the thread has no subject.
  final String title;
  final String excerpt;

  /// Files in the thread, the first post's included.
  final int imageCount;
  final ChanMedia? cover;

  String get key => '$board/$no';

  String get displayTitle {
    if (title.isNotEmpty) return title;
    if (excerpt.isNotEmpty) return excerpt;
    return 'Thread $no';
  }

  factory ChanThread.fromPost(String board, Map<String, dynamic> post) =>
      ChanThread(
        board: board,
        no: post['no'] as int,
        title: plainText(post['sub'] as String? ?? ''),
        excerpt: _shorten(plainText(post['com'] as String? ?? '')),
        imageCount:
            (post['images'] as int? ?? 0) + (post['tim'] == null ? 0 : 1),
        cover: ChanMedia.fromPost(board, post),
      );

  factory ChanThread.fromJson(Map<String, dynamic> json) {
    final board = json['board'] as String;
    final cover = json['cover'] as Map<String, dynamic>?;
    return ChanThread(
      board: board,
      no: json['no'] as int,
      title: json['title'] as String,
      excerpt: json['excerpt'] as String,
      imageCount: json['imageCount'] as int,
      cover: cover == null ? null : ChanMedia.fromPost(board, cover),
    );
  }

  Map<String, dynamic> toJson() => {
        'board': board,
        'no': no,
        'title': title,
        'excerpt': excerpt,
        'imageCount': imageCount,
        'cover': cover?.toJson(),
      };
}

/// The media of an opened thread.
class ThreadContent {
  const ThreadContent({
    required this.info,
    required this.media,
    required this.archived,
  });

  final ChanThread info;
  final List<ChanMedia> media;

  /// Archived threads no longer get new posts and disappear soon after.
  final bool archived;
}

List<ChanBoard> parseBoards(Map<String, dynamic> json) => [
      for (final b in (json['boards'] as List).cast<Map<String, dynamic>>())
        // /f/ only has Flash files, which phones cannot show.
        if (b['board'] != 'f')
          ChanBoard(
            id: b['board'] as String,
            title: plainText(b['title'] as String? ?? ''),
            worksafe: b['ws_board'] == 1,
          ),
    ];

/// Threads in 4chan's own order: most recently active first.
List<ChanThread> parseCatalog(String board, List<dynamic> json) => [
      for (final page in json.cast<Map<String, dynamic>>())
        for (final post
            in (page['threads'] as List? ?? const []).cast<Map<String, dynamic>>())
          ChanThread.fromPost(board, post),
    ];

ThreadContent parseThread(String board, Map<String, dynamic> json) {
  final posts = (json['posts'] as List).cast<Map<String, dynamic>>();
  return ThreadContent(
    info: ChanThread.fromPost(board, posts.first),
    media: posts.map((post) => ChanMedia.fromPost(board, post)).nonNulls.toList(),
    archived: posts.first['archived'] == 1,
  );
}

const _entities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
};

/// Turns a post's HTML into one line of plain text.
String plainText(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>'), ' ')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|\w+);'), (m) {
      final name = m[1]!;
      if (!name.startsWith('#')) return _entities[name] ?? m[0]!;
      final code = name.startsWith('#x')
          ? int.tryParse(name.substring(2), radix: 16)
          : int.tryParse(name.substring(1));
      return code == null || code > 0x10FFFF ? '' : String.fromCharCode(code);
    })
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _shorten(String text) {
  const max = 300;
  if (text.length <= max) return text;
  return String.fromCharCodes(text.runes.take(max));
}

/// Reads what someone typed as a board: `wg`, `/wg/`, ` WG `.
/// Null if it cannot be a board name.
String? normalizeBoard(String input) {
  final name = input.trim().toLowerCase().replaceAll('/', '');
  return RegExp(r'^[a-z0-9]{1,10}$').hasMatch(name) ? name : null;
}

String formatBytes(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).round()} MB';
  return '${(bytes / 1024).ceil()} KB';
}

String countLabel(int count) => count == 1 ? '1 image' : '$count images';
