import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'aircon.dart';

/// Seed colors offered for the app's color theme.
enum ColorSeed {
  baseline('M3 Baseline', Color(0xff6750a4)),
  indigo('Indigo', Colors.indigo),
  blue('Blue', Colors.blue),
  teal('Teal', Colors.teal),
  green('Green', Colors.green),
  yellow('Yellow', Colors.yellow),
  orange('Orange', Colors.orange),
  deepOrange('Deep Orange', Colors.deepOrange),
  pink('Pink', Colors.pink);

  const ColorSeed(this.label, this.color);
  final String label;
  final Color color;
}

/// App settings, saved in the platform's persistent storage.
class AppSettings extends ChangeNotifier {
  static const _darkModeKey = 'darkMode';
  static const _colorSeedKey = 'colorSeed';
  static const _airconsKey = 'aircons';
  static const _showRoomTempKey = 'showRoomTemp';
  static const _showOutdoorTempKey = 'showOutdoorTemp';
  static const _showCompressorFreqKey = 'showCompressorFreq';
  static const _showHeatExchangerTempKey = 'showHeatExchangerTemp';
  static const _showFanSpeedKey = 'showFanSpeed';

  final SharedPreferences _prefs;

  AppSettings._(this._prefs);

  /// Reads the saved settings. Call once, before the app starts.
  static Future<AppSettings> load() async {
    return AppSettings._(await SharedPreferences.getInstance());
  }

  bool get darkMode => _prefs.getBool(_darkModeKey) ?? false;

  Future<void> setDarkMode(bool value) async {
    await _prefs.setBool(_darkModeKey, value);
    notifyListeners();
  }

  // Which monitor readings are shown on each aircon panel.
  bool get showRoomTemp => _prefs.getBool(_showRoomTempKey) ?? true;

  Future<void> setShowRoomTemp(bool value) async {
    await _prefs.setBool(_showRoomTempKey, value);
    notifyListeners();
  }

  bool get showOutdoorTemp => _prefs.getBool(_showOutdoorTempKey) ?? true;

  Future<void> setShowOutdoorTemp(bool value) async {
    await _prefs.setBool(_showOutdoorTempKey, value);
    notifyListeners();
  }

  bool get showCompressorFreq =>
      _prefs.getBool(_showCompressorFreqKey) ?? false;

  Future<void> setShowCompressorFreq(bool value) async {
    await _prefs.setBool(_showCompressorFreqKey, value);
    notifyListeners();
  }

  bool get showHeatExchangerTemp =>
      _prefs.getBool(_showHeatExchangerTempKey) ?? false;

  Future<void> setShowHeatExchangerTemp(bool value) async {
    await _prefs.setBool(_showHeatExchangerTempKey, value);
    notifyListeners();
  }

  bool get showFanSpeed => _prefs.getBool(_showFanSpeedKey) ?? false;

  Future<void> setShowFanSpeed(bool value) async {
    await _prefs.setBool(_showFanSpeedKey, value);
    notifyListeners();
  }

  /// Saved by name, so reordering the enum doesn't change a saved choice.
  ColorSeed get colorSeed {
    final name = _prefs.getString(_colorSeedKey);
    return ColorSeed.values.firstWhere(
      (seed) => seed.name == name,
      orElse: () => ColorSeed.baseline,
    );
  }

  Future<void> setColorSeed(ColorSeed value) async {
    await _prefs.setString(_colorSeedKey, value.name);
    notifyListeners();
  }

  /// The configured aircons, empty until the user adds some.
  List<Aircon> get aircons {
    final raw = _prefs.getString(_airconsKey);
    if (raw == null) return [];
    return [
      for (final item in jsonDecode(raw) as List)
        Aircon.fromJson(item as Map<String, dynamic>),
    ];
  }

  Future<void> setAircons(List<Aircon> value) async {
    await _prefs.setString(
      _airconsKey,
      jsonEncode([for (final aircon in value) aircon.toJson()]),
    );
    notifyListeners();
  }

  /// Adds [aircon], or replaces the one with the same id.
  Future<void> saveAircon(Aircon aircon) {
    final list = aircons;
    final index = list.indexWhere((a) => a.id == aircon.id);
    if (index == -1) {
      list.add(aircon);
    } else {
      list[index] = aircon;
    }
    return setAircons(list);
  }

  Future<void> deleteAircon(String id) => setAircons([
    for (final a in aircons)
      if (a.id != id) a,
  ]);
}
