import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_settings.dart';
import 'manage_aircons.dart';

/// Fullscreen settings menu, opened over the main page.
class SettingsPage extends StatelessWidget {
  final AppSettings settings;

  const SettingsPage({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.light
          ? Colors.white
          : null,
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          children: [
            ListTile(
              title: const Text('Manage Aircons'),
              leading: const Icon(Symbols.fan_indirect),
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
          ],
        ),
      ),
    );
  }
}
