import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'daikin_api.dart';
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
        theme: ThemeData(
          colorSchemeSeed: settings.colorSeed.color,
          brightness: Brightness.light,
        ),
        darkTheme: ThemeData(
          colorSchemeSeed: settings.colorSeed.color,
          brightness: Brightness.dark,
        ),
        themeMode: settings.darkMode ? ThemeMode.dark : ThemeMode.light,
        home: ControlInfoPage(settings: settings),
      ),
    );
  }
}

/// Offset subtracted from the monitor's raw room temp to get the room temp.
const double roomTempOffset = 4;

/// Period of the automatic reload, while the app is active.
const Duration autoReloadPeriod = Duration(seconds: 30);

/// A non-forced reload is ignored if the previous one is more recent than
/// this. Slightly shorter than [autoReloadPeriod], otherwise the periodic
/// reload would often be ignored: it fires just under 30s after the last one.
const Duration minReloadInterval = Duration(seconds: 25);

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
    _autoReloadTimer = Timer.periodic(autoReloadPeriod, (_) {
      _reload.reloadAll();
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

  Widget _buildPage(BuildContext context, List<Aircon> aircons) {
    return Scaffold(
      appBar: AppBar(title: const Text('Daikin')),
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
                      // Thin rounded frame around each aircon.
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: AirconPanel(
                          // A new key recreates the panel when the host
                          // changes, so it talks to the new address.
                          key: ValueKey('${aircon.id}@${aircon.host}'),
                          aircon: aircon,
                          reload: _reload,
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

/// A panel's reload function. Unless [force] is true, the reload is ignored
/// if the panel was reloaded less than [minReloadInterval] ago.
typedef Reloader = Future<void> Function({bool force});

/// Collects the reload functions of the panels, to reload them all at once.
class ReloadController {
  final _reloaders = <Reloader>{};

  void add(Reloader reloader) => _reloaders.add(reloader);

  void remove(Reloader reloader) => _reloaders.remove(reloader);

  Future<void> reloadAll({bool force = false}) => Future.wait([
    for (final reloader in _reloaders.toList()) reloader(force: force),
  ]);
}

/// Shows and controls one aircon.
class AirconPanel extends StatefulWidget {
  final Aircon aircon;
  final ReloadController reload;

  const AirconPanel({super.key, required this.aircon, required this.reload});

  @override
  State<AirconPanel> createState() => _AirconPanelState();
}

class _AirconPanelState extends State<AirconPanel> {
  late final DaikinApi _api = DaikinApi(host: widget.aircon.host);

  // Last values read from the aircon. They stay on screen while a reload
  // is in progress.
  ControlInfo? _info;
  Object? _infoError;
  MonitorData? _monitor;
  Object? _monitorError;

  @override
  void initState() {
    super.initState();
    widget.reload.add(_reload);

    // Load the values as soon as the panel is shown.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  @override
  void dispose() {
    widget.reload.remove(_reload);
    _refreshTimer?.cancel();
    _api.close();
    super.dispose();
  }

  // True while this aircon is being reloaded: the reload button shows a
  // loader.
  bool _reloading = false;

  // When the last reload started. null if there was none yet.
  DateTime? _lastReload;

  /// Reloads everything (reload button, reload all, after a command).
  /// Unless [force] is true, it is ignored if the last reload is too recent.
  Future<void> _reload({bool force = false}) async {
    if (_reloading) return;
    final lastReload = _lastReload;
    if (!force &&
        lastReload != null &&
        DateTime.now().difference(lastReload) < minReloadInterval) {
      return;
    }

    _lastReload = DateTime.now();
    setState(() => _reloading = true);
    await Future.wait([_reloadControl(), _reloadMonitor()]);
    if (mounted) setState(() => _reloading = false);
  }

  Future<void> _reloadControl() async {
    try {
      final info = await _api.getControlInfo();
      if (!mounted) return;
      setState(() {
        _info = info;
        _infoError = null;
        _shownPower = null;
        _shownTemp = null;
      });
    } catch (e) {
      if (mounted) setState(() => _infoError = e);
    }
  }

  /// The monitor data is only used for the room temp.
  Future<void> _reloadMonitor() async {
    try {
      final monitor = await _api.getMonitorData();
      if (!mounted) return;
      setState(() {
        _monitor = monitor;
        _monitorError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _monitorError = e);
    }
  }

  // True while a command is being sent: the buttons are disabled.
  bool _busy = false;

  // Delayed refresh scheduled after a command.
  Timer? _refreshTimer;

  // Power state shown on screen until the next refresh. null means: show
  // the value read from the aircon.
  bool? _shownPower;

  // Set temp chosen with the slider, shown until the next refresh. null
  // means: show the value read from the aircon.
  double? _shownTemp;

  // Range of the slider.
  static const minTemp = 15.0;
  static const maxTemp = 30.0;

  /// Sends a command to the aircon. If the caller already updated the
  /// screen, [restore] undoes that update if the command fails.
  Future<void> _send(
    Future<void> Function() command, {
    VoidCallback? restore,
  }) async {
    setState(() => _busy = true);
    try {
      await command();
    } catch (e) {
      if (mounted) {
        if (restore != null) setState(restore);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) {
        // Re-enable the buttons as soon as the call is done.
        setState(() => _busy = false);

        // Refresh in background after 1s, to show the aircon's real values.
        // Restarting the timer on each click gives a single refresh after
        // a burst of clicks.
        _refreshTimer?.cancel();
        _refreshTimer = Timer(
          const Duration(seconds: 1),
          () => _reload(force: true),
        );
      }
    }
  }

  /// Called by the +/- buttons: changes the set temp by [delta] degrees.
  /// The aircon applies the delta to its own current set temp.
  Future<void> _changeTemp(double delta) async {
    if (_busy) return;
    setState(() => _shownTemp = null);
    await _send(() => _api.setControl(setTempDelta: delta));
  }

  /// Called when the slider handle is released: sets the temp to [temp].
  Future<void> _setTemp(double temp) async {
    if (_busy) return;
    await _send(
      () => _api.setControl(setTemp: temp),
      restore: () => _shownTemp = null,
    );
  }

  /// Called by the power button: switches the aircon on or off.
  Future<void> _togglePower(ControlInfo info) async {
    if (_busy) return;
    final wasOn = _shownPower ?? info.power == '1';

    setState(() => _shownPower = !wasOn);
    await _send(
      () => _api.setControl(power: wasOn ? '0' : '1'),
      restore: () => _shownPower = wasOn,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Reload button on the top right of the panel, replaced by a loader
    // while reloading.
    final reloadButton = _reloading
        ? const SizedBox.square(
            dimension: 48,
            child: Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            ),
          )
        : IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload',
            onPressed: () => _reload(force: true),
          );

    return Stack(
      children: [
        _buildContent(context),

        // Overlaid on the top right corner, independently of the content.
        Positioned(top: 0, right: 0, child: reloadButton),
      ],
    );
  }

  Widget _buildContent(BuildContext context) {
    final info = _info;
    if (_infoError != null) {
      return Text('${widget.aircon.name}\nError: $_infoError');
    }
    if (info == null) {
      return Text(
        widget.aircon.name,
        style: Theme.of(context).textTheme.titleMedium,
      );
    }

    // The temp can't be changed while a change is in progress, or
    // when the aircon reports no numeric set temp (e.g. fan mode).
    final canChange = !_busy && double.tryParse(info.setTemp) != null;

    final isOn = _shownPower ?? info.power == '1';

    // Slider position: the value being set, else the aircon's set temp.
    // Clamped, as the aircon's range can differ from the slider's.
    final sliderTemp = (_shownTemp ?? double.tryParse(info.setTemp) ?? minTemp)
        .clamp(minTemp, maxTemp);

    final monitor = _monitor;
    final rawRoomTemp = monitor?.rawRoomTemp;
    final String roomTemp;
    if (_monitorError != null) {
      roomTemp = 'error';
    } else if (monitor == null) {
      roomTemp = '...';
    } else if (rawRoomTemp == null) {
      roomTemp = '--';
    } else {
      roomTemp = (rawRoomTemp - roomTempOffset).toStringAsFixed(1);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.aircon.name,
          style: Theme.of(context).textTheme.titleMedium,
        ),

        // Power button: outlined when off, filled when the aircon is on.
        IconButton.outlined(
          isSelected: isOn,
          icon: const Icon(Icons.power_settings_new),
          style: isOn
              ? IconButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                )
              : null,
          tooltip: isOn ? 'Power off' : 'Power on',
          onPressed: _busy ? null : () => _togglePower(info),
        ),
        Text('mode : ${info.mode}'),
        Text('room temp : $roomTemp'),
        Text('set temp : ${info.setTemp}'),
        const SizedBox(height: 16),

        // -/+ buttons to change the set temp by 0.5 degree, with a slider
        // in between.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton.filled(
              icon: const Icon(Icons.remove),
              tooltip: '-0.5°',
              onPressed: canChange ? () => _changeTemp(-0.5) : null,
            ),
            SizedBox(
              width: 200,
              child: Slider(
                value: sliderTemp,
                min: minTemp,
                max: maxTemp,
                divisions: ((maxTemp - minTemp) / 0.5).round(),
                label: sliderTemp.toStringAsFixed(1),
                // Only moves the handle on screen. The command is sent once,
                // when the handle is released.
                onChanged: canChange
                    ? (value) => setState(() => _shownTemp = value)
                    : null,
                onChangeEnd: canChange ? _setTemp : null,
              ),
            ),
            IconButton.filled(
              icon: const Icon(Icons.add),
              tooltip: '+0.5°',
              onPressed: canChange ? () => _changeTemp(0.5) : null,
            ),
          ],
        ),
      ],
    );
  }
}
