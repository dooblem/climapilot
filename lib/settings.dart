import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// App settings, saved in the platform's persistent storage.
class AppSettings extends ChangeNotifier {
  static const _darkModeKey = 'darkMode';
  static const _colorSeedKey = 'colorSeed';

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
