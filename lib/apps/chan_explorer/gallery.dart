import 'dart:io';

import 'package:gal/gal.dart';

/// Saving failed for a reason that will hit every other file too.
class GalleryBlocked implements Exception {
  const GalleryBlocked(this.message);
  final String message;
}

/// The phone's photo gallery, behind an interface so tests can fake it.
abstract class Gallery {
  Future<void> save(File file, {required bool video});
}

class PhoneGallery implements Gallery {
  static const album = 'This App Exists';

  @override
  Future<void> save(File file, {required bool video}) async {
    try {
      await (video
          ? Gal.putVideo(file.path, album: album)
          : Gal.putImage(file.path, album: album));
    } on GalException catch (e) {
      if (e.type == GalExceptionType.permissionDenied) {
        throw const GalleryBlocked('No permission to save to the gallery.');
      }
      if (e.type == GalExceptionType.notEnoughSpace) {
        throw const GalleryBlocked('Your phone is out of storage space.');
      }
      rethrow;
    }
  }
}
