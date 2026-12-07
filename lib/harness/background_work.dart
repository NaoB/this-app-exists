import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Ids of the mini apps currently working in the background.
///
/// While it is not empty, pressing Back on the home screen sends the app to
/// the background (like Home) instead of closing it, which would kill the
/// running work.
final backgroundWork = ValueNotifier<Set<String>>(const {});

void setBackgroundWork(String appId, {required bool active}) {
  final current = backgroundWork.value;
  if (current.contains(appId) == active) return;
  backgroundWork.value =
      active ? {...current, appId} : (current.toSet()..remove(appId));
}

/// Sends the app to the background without closing it. Replaceable in tests.
void Function() minimizeApp = FlutterForegroundTask.minimizeApp;
