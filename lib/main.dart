import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'daikin_api.dart';

void main() {
  runApp(const MainApp());
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(home: ControlInfoPage());
  }
}

/// Offset subtracted from the sensor's `htemp` to get the room temp.
const double roomTempOffset = 4;

/// Hosts of the aircons shown on the page.
const List<String> airconHosts = ['192.168.1.15', '192.168.1.16'];

class ControlInfoPage extends StatefulWidget {
  const ControlInfoPage({super.key});

  @override
  State<ControlInfoPage> createState() => _ControlInfoPageState();
}

class _ControlInfoPageState extends State<ControlInfoPage> {
  // Lets the app bar button reload every AirconPanel.
  final _reload = ReloadController();

  // True while the panels are being reloaded: the button shows a loader.
  bool _reloading = false;

  Future<void> _reloadAll() async {
    setState(() => _reloading = true);
    await _reload.reloadAll();
    if (mounted) setState(() => _reloading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daikin'),
        actions: [
          if (_reloading)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Reload',
              onPressed: _reloadAll,
            ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          child: Wrap(
            spacing: 48,
            runSpacing: 32,
            children: [
              for (final host in airconHosts)
                AirconPanel(host: host, reload: _reload),
            ],
          ),
        ),
      ),
    );
  }
}

/// Collects the reload functions of the panels, to reload them all at once.
class ReloadController {
  final _reloaders = <Future<void> Function()>{};

  void add(Future<void> Function() reloader) => _reloaders.add(reloader);

  void remove(Future<void> Function() reloader) => _reloaders.remove(reloader);

  Future<void> reloadAll() =>
      Future.wait([for (final reloader in _reloaders.toList()) reloader()]);
}

/// Shows and controls one aircon.
class AirconPanel extends StatefulWidget {
  final String host;
  final ReloadController reload;

  const AirconPanel({super.key, required this.host, required this.reload});

  @override
  State<AirconPanel> createState() => _AirconPanelState();
}

class _AirconPanelState extends State<AirconPanel> {
  late final DaikinApi _api = DaikinApi(host: widget.host);

  // Last values read from the aircon. They stay on screen while a reload
  // is in progress.
  ControlInfo? _info;
  Object? _infoError;
  SensorInfo? _sensorInfo;
  Object? _sensorError;

  @override
  void initState() {
    super.initState();
    widget.reload.add(_reload);
    _reload();
  }

  @override
  void dispose() {
    widget.reload.remove(_reload);
    _refreshTimer?.cancel();
    _api.close();
    super.dispose();
  }

  /// Reloads everything (app start and Reload button).
  Future<void> _reload() async {
    await Future.wait([_reloadControl(), _reloadSensor()]);
  }

  /// Reloads only the control info, after a command was sent.
  Future<void> _reloadControl() async {
    try {
      final info = await _api.getControlInfo();
      if (!mounted) return;
      setState(() {
        _info = info;
        _infoError = null;
        _shownTemp = null;
        _shownPower = null;
      });
    } catch (e) {
      if (mounted) setState(() => _infoError = e);
    }
  }

  Future<void> _reloadSensor() async {
    try {
      final sensorInfo = await _api.getSensorInfo();
      if (!mounted) return;
      setState(() {
        _sensorInfo = sensorInfo;
        _sensorError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _sensorError = e);
    }
  }

  // True while a command is being sent: the buttons are disabled.
  bool _busy = false;

  // Delayed refresh scheduled after a command.
  Timer? _refreshTimer;

  // Temp shown on screen and used as base for further clicks until the
  // next refresh. null means: show the value read from the aircon.
  double? _shownTemp;

  // Same for the power state.
  bool? _shownPower;

  /// Sends a command to the aircon, with the screen already updated by
  /// the caller. [restore] undoes the screen update if the command fails.
  Future<void> _send(
    Future<void> Function() command, {
    required VoidCallback restore,
  }) async {
    setState(() => _busy = true);
    try {
      await command();
    } catch (e) {
      if (mounted) {
        setState(restore);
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
        _refreshTimer = Timer(const Duration(seconds: 1), _reloadControl);
      }
    }
  }

  /// Called by the +/- buttons: changes the set temp by [delta] degrees.
  Future<void> _changeTemp(ControlInfo info, double delta) async {
    // Start from the temp on screen (it may not be refreshed yet).
    final current = _shownTemp ?? double.tryParse(info.setTemp);
    if (current == null || _busy) return;
    final newTemp = current + delta;

    // First update the screen, then send the new temp to the aircon.
    setState(() => _shownTemp = newTemp);
    await _send(
      () => _api.setControl(setTemp: newTemp),
      restore: () => _shownTemp = current,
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
    final info = _info;
    if (_infoError != null) {
      return Text('${widget.host}\nError: $_infoError');
    }
    if (info == null) {
      return const CircularProgressIndicator();
    }

    // The temp can't be changed while a change is in progress, or
    // when the aircon reports no numeric set temp (e.g. fan mode).
    final canChange = !_busy && double.tryParse(info.setTemp) != null;

    final isOn = _shownPower ?? info.power == '1';

    final sensor = _sensorInfo;
    final String roomTemp;
    if (_sensorError != null) {
      roomTemp = 'error';
    } else if (sensor == null) {
      roomTemp = '...';
    } else {
      final htemp = double.tryParse(sensor.insideTemp);
      roomTemp = htemp == null
          ? sensor.insideTemp
          : (htemp - roomTempOffset).toStringAsFixed(1);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.host, style: Theme.of(context).textTheme.titleMedium),

        // Power button: filled when the aircon is on.
        IconButton(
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
        // Shows the just-clicked temp until the next refresh.
        Text('set temp : ${_shownTemp?.toStringAsFixed(1) ?? info.setTemp}'),
        const SizedBox(height: 16),

        // -/+ buttons to change the set temp by 0.5 degree.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton.filled(
              icon: const Icon(Icons.remove),
              tooltip: '-0.5°',
              onPressed: canChange ? () => _changeTemp(info, -0.5) : null,
            ),
            const SizedBox(width: 16),
            IconButton.filled(
              icon: const Icon(Icons.add),
              tooltip: '+0.5°',
              onPressed: canChange ? () => _changeTemp(info, 0.5) : null,
            ),
          ],
        ),
      ],
    );
  }
}
