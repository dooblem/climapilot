import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manage_aircons.dart';

/// Seed colors offered for the app's color theme.
enum ColorSeed {
  baseColor('M3 Baseline', Color(0xff6750a4)),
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

/// An aircon configured by the user.
class Aircon {
  /// Stable identifier, kept when the name or host is edited.
  final String id;
  final String name;
  final String host;

  const Aircon({required this.id, required this.name, required this.host});

  Map<String, String> toJson() => {'id': id, 'name': name, 'host': host};

  factory Aircon.fromJson(Map<String, dynamic> json) => Aircon(
    id: json['id'] as String,
    name: json['name'] as String,
    host: json['host'] as String,
  );
}

/// App settings, saved in the platform's persistent storage.
class AppSettings extends ChangeNotifier {
  static const _darkModeKey = 'darkMode';
  static const _colorSeedKey = 'colorSeed';
  static const _airconsKey = 'aircons';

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

  /// Saved by name, so reordering the enum doesn't change a saved choice.
  ColorSeed get colorSeed {
    final name = _prefs.getString(_colorSeedKey);
    return ColorSeed.values.firstWhere(
      (seed) => seed.name == name,
      orElse: () => ColorSeed.baseColor,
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

/// Fullscreen settings menu, opened over the main page.
class SettingsPage extends StatelessWidget {
  final AppSettings settings;

  const SettingsPage({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          children: [

            ListTile(
              title: const Text('Manage Aircons'),
              leading: const Icon(Icons.ac_unit),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ManageAirconsPage(settings: settings),
                ),
              ),
            ),

            SwitchListTile(
              title: const Text('Dark mode'),
              value: settings.darkMode,
              onChanged: settings.setDarkMode,
            ),

            // Color theme: one round swatch per seed color.
            ListTile(
              title: const Text('Color theme'),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final seed in ColorSeed.values)
                      IconButton.filled(
                        tooltip: seed.label,
                        style: IconButton.styleFrom(
                          backgroundColor: seed.color,
                          foregroundColor:
                              ThemeData.estimateBrightnessForColor(
                                    seed.color,
                                  ) ==
                                  Brightness.dark
                              ? Colors.white
                              : Colors.black,
                        ),
                        icon: Icon(
                          seed == settings.colorSeed ? Icons.check : null,
                        ),
                        onPressed: () => settings.setColorSeed(seed),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
