import 'package:material_ui/material_ui.dart';

import 'app_settings.dart';
import 'manage_aircons.dart';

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
              title: const Text('Show Room Temperature'),
              value: settings.showRoomTemp,
              onChanged: settings.setShowRoomTemp,
            ),

            SwitchListTile(
              title: const Text('Show Outdoor Temperature'),
              value: settings.showOutdoorTemp,
              onChanged: settings.setShowOutdoorTemp,
            ),

            SwitchListTile(
              title: const Text('Show Compressor Frequency'),
              value: settings.showCompressorFreq,
              onChanged: settings.setShowCompressorFreq,
            ),

            SwitchListTile(
              title: const Text('Show Heat Exchanger Temp'),
              value: settings.showHeatExchangerTemp,
              onChanged: settings.setShowHeatExchangerTemp,
            ),

            SwitchListTile(
              title: const Text('Show Fan Speed'),
              value: settings.showFanSpeed,
              onChanged: settings.setShowFanSpeed,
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
