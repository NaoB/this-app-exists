import 'package:flutter/material.dart';

import 'mini_app.dart';

/// Navigator of the whole harness, so code outside the widget tree
/// (e.g. a notification tap) can open a mini app.
final harnessNavigatorKey = GlobalKey<NavigatorState>();

/// Route used to open a mini app. Named after its id.
Route<void> miniAppRoute(MiniApp app) => MaterialPageRoute(
      settings: RouteSettings(name: app.id),
      builder: app.builder,
    );

/// Brings [app] to the front: pops back to it if it is already open,
/// otherwise goes back home and opens it.
void openMiniApp(MiniApp app) {
  final navigator = harnessNavigatorKey.currentState;
  if (navigator == null) return;
  var alreadyOpen = false;
  navigator.popUntil((route) {
    if (route.settings.name == app.id) {
      alreadyOpen = true;
      return true;
    }
    return route.isFirst;
  });
  if (!alreadyOpen) navigator.push(miniAppRoute(app));
}
