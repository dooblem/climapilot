import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'aircon.dart';
import 'aircon_panel.dart';
import 'app_settings.dart';
import 'settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await AppSettings.load();
  runApp(MainApp(settings: settings));
}

class MainApp extends StatelessWidget {
  final AppSettings settings;

  const MainApp({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    // Rebuilds the app when a setting changes (e.g. the theme).
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => MaterialApp(
        title: "ClimaPilot",
        theme: ColorSeed.baseline.theme(Brightness.light),
        darkTheme: ColorSeed.baseline.theme(Brightness.dark),
        themeMode: settings.darkMode ? ThemeMode.dark : ThemeMode.light,
        home: ControlInfoPage(settings: settings),
      ),
    );
  }
}

/// Period of the automatic reload, while the app is active.
const Duration autoReloadPeriod = Duration(seconds: 30);

class ControlInfoPage extends StatefulWidget {
  final AppSettings settings;

  const ControlInfoPage({super.key, required this.settings});

  @override
  State<ControlInfoPage> createState() => _ControlInfoPageState();
}

class _ControlInfoPageState extends State<ControlInfoPage> {
  // Used to reload every AirconPanel at once.
  final _reload = ReloadController();

  // Reloads all the panels when the app regains focus.
  late final AppLifecycleListener _lifecycleListener;

  // Reloads all the panels periodically, while the app is active.
  Timer? _autoReloadTimer;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onStateChange: _onLifecycleChange,
    );
    _startAutoReload();
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _autoReloadTimer?.cancel();
    super.dispose();
  }

  void _onLifecycleChange(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reload.reloadAll();
      _startAutoReload();
    } else {
      // Not focused or not visible: no need to poll the aircons.
      _autoReloadTimer?.cancel();
    }
  }

  void _startAutoReload() {
    _autoReloadTimer?.cancel();
    // Forced: the periodic reload must not depend on the last reload time.
    _autoReloadTimer = Timer.periodic(autoReloadPeriod, (_) {
      _reload.reloadAll(force: true);
    });
  }

  /// Opens the fullscreen settings menu over this page.
  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsPage(settings: widget.settings),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Rebuilds when the configured aircons change.
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) => _buildPage(context, widget.settings.aircons),
    );
  }

  /// An aircon panel in a frame, with its readings under the frame.
  Widget _buildAircon(BuildContext context, Aircon aircon) {
    return AirconPanel(
      // A new key recreates the panel when the host changes, so it talks to
      // the new address.
      key: ValueKey('${aircon.id}@${aircon.host}'),
      aircon: aircon,
      settings: widget.settings,
      reload: _reload,
      builder: (context, panel, readings) => IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildFrame(context, panel),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: readings,
            ),
          ],
        ),
      ),
    );
  }

  /// Thin rounded frame around an aircon panel, raised at Material 3
  /// elevation level 3 (6dp).
  Widget _buildFrame(BuildContext context, Widget panel) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.onInverseSurface,
      elevation: 6,
      shadowColor: colors.shadow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.outline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: panel,
      ),
    );
  }

  Widget _buildPage(BuildContext context, List<Aircon> aircons) {
    return Scaffold(
      //appBar: AppBar(title: const Text('Daikin')),
      body: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Wrap(
                  spacing: 48,
                  runSpacing: 32,
                  children: [
                    for (final aircon in aircons)
                      // Each aircon has its own color theme, in the current
                      // light or dark brightness.
                      Theme(
                        data: aircon.colorSeed.theme(
                          Theme.of(context).brightness,
                        ),
                        // Builder: the frame reads the aircon's theme.
                        child: Builder(
                          builder: (context) => _buildAircon(context, aircon),
                        ),
                      ),
                  ],
                ),
              ),

              if (aircons.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No aircon configured. Add one in the settings.',
                    textAlign: TextAlign.center,
                  ),
                ),

              // Settings button, below the aircons: it scrolls with them.
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: IconButton(
                    icon: const Icon(Icons.settings),
                    tooltip: 'Settings',
                    onPressed: _openSettings,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
