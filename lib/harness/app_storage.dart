import 'package:shared_preferences/shared_preferences.dart';

/// Small key/value storage kept **on the device**, namespaced per mini app.
///
/// Usage: `final storage = AppStorage('my_app');`
/// Keys are stored as `<appId>.<key>` so mini apps never collide.
class AppStorage {
  AppStorage(this.appId);

  final String appId;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  String _key(String key) => '$appId.$key';

  Future<double?> getDouble(String key) async =>
      (await _prefs).getDouble(_key(key));

  Future<void> setDouble(String key, double value) async =>
      (await _prefs).setDouble(_key(key), value);

  Future<bool?> getBool(String key) async => (await _prefs).getBool(_key(key));

  Future<void> setBool(String key, bool value) async =>
      (await _prefs).setBool(_key(key), value);

  Future<String?> getString(String key) async =>
      (await _prefs).getString(_key(key));

  Future<void> setString(String key, String value) async =>
      (await _prefs).setString(_key(key), value);
}
