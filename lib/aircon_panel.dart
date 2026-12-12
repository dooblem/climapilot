import 'dart:async';

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'aircon.dart';
import 'app_settings.dart';
import 'daikin_api.dart';

/// Offset subtracted from the monitor's raw room temp to get the room temp.
const double roomTempOffset = 4;

/// A non-forced reload is ignored if the previous one is more recent than
/// this. Protects the aircon from being polled too often when the OS sends
/// many resume events. Only user actions (force) may reload sooner.
const Duration minReloadInterval = Duration(seconds: 30);

/// Icon and name of an aircon `mode` code, or null if the code is unknown.
/// See mode-info.md. Auto has several codes (0, 1 and 7).
({IconData icon, String name})? modeDisplay(String? mode) {
  switch (mode) {
    case '0':
    case '1':
    case '7':
      return (
        icon: Icons.auto_mode,
        name: 'Auto',
      ); // todo replace icon: pretty bad
    case '2':
      return (icon: Icons.water_drop, name: 'Dry');
    case '3':
      return (icon: Icons.ac_unit, name: 'Cool');
    case '4':
      return (icon: Icons.wb_sunny, name: 'Heat');
    case '6':
      return (icon: Icons.wind_power, name: 'Fan');
    default:
      return null;
  }
}

/// Mode codes the user can select, in display order: dry, cool, heat, fan.
const selectableModes = ['4', '3', '6', '2'];

/// Icon and name of a fan rate (`f_rate`) code, or null if the code is
/// unknown. 3 to 7 are the speed levels 1 to 5.
({IconData icon, String name})? fanRateDisplay(String? rate) {
  switch (rate) {
    case 'A':
      return (icon: Symbols.rotate_auto, name: 'Auto');
    case 'B':
      return (icon: Symbols.park, name: 'Silence');
    case '3':
      return (icon: Symbols.counter_1, name: 'Level 1');
    case '4':
      return (icon: Symbols.counter_2, name: 'Level 2');
    case '5':
      return (icon: Symbols.counter_3, name: 'Level 3');
    case '6':
      return (icon: Symbols.counter_4, name: 'Level 4');
    case '7':
      return (icon: Symbols.counter_5, name: 'Level 5');
    default:
      return null;
  }
}

/// Icon and name of a fan direction (`f_dir`) code, or null if the code is
/// unknown.
({IconData icon, String name})? fanDirDisplay(String? dir) {
  switch (dir) {
    case '0':
      return (icon: Symbols.sync_disabled, name: 'Swing off');
    case '1':
      return (icon: Symbols.height, name: 'Vertical swing');
    case '2':
      return (icon: Symbols.arrows_outward, name: 'Horizontal swing');
    case '3':
      return (icon: Symbols.drag_pan, name: 'Vertical and horizontal swing');
    default:
      return null;
  }
}

/// Fan rate codes the user can select, in display order: auto, silence, then
/// levels 1 to 5.
const selectableFanRates = ['A', 'B', '3', '4', '5', '6', '7'];

/// Fan direction codes the user can select, in display order.
const selectableFanDirs = ['0', '1', '2', '3'];

/// Icon and name of a code, or null if the code is unknown.
typedef Display = ({IconData icon, String name})? Function(String? code);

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
  final AppSettings settings;
  final ReloadController reload;

  const AirconPanel({
    super.key,
    required this.aircon,
    required this.settings,
    required this.reload,
  });

  @override
  State<AirconPanel> createState() => _AirconPanelState();
}

class _AirconPanelState extends State<AirconPanel> {
  // Range of the slider.
  static const minTemp = 15.0;
  static const maxTemp = 30.0;

  late final DaikinApi _api = DaikinApi(host: widget.aircon.host);

  // Last values read from the aircon. They stay on screen while a reload
  // is in progress.
  ControlInfo? _info;
  Object? _infoError;
  MonitorData? _monitor;
  Object? _monitorError;

  // True while this aircon is being reloaded: the reload button shows a
  // loader.
  bool _reloading = false;

  // When the last reload started. null if there was none yet.
  DateTime? _lastReload;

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

  // Mode chosen by the user, shown until the next refresh. null means: show
  // the value read from the aircon.
  String? _shownMode;

  // Fan rate and direction chosen by the user, shown until the next refresh.
  // null means: show the value read from the aircon.
  String? _shownFanRate;
  String? _shownFanDir;

  // Open and close the popup rows of selectable modes, fan rates and fan
  // directions.
  final _modeMenu = MenuController();
  final _fanRateMenu = MenuController();
  final _fanDirMenu = MenuController();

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
    try {
      await Future.wait([_reloadControl(), _reloadMonitor()]);
    } finally {
      // Always stop the loader, even if a reload step throws
      if (mounted) setState(() => _reloading = false);
    }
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
        _shownMode = null;
        _shownFanRate = null;
        _shownFanDir = null;
      });
    } catch (e) {
      // Also drop the unconfirmed values, so they are never kept after a
      // failed refresh.
      if (mounted) {
        setState(() {
          _infoError = e;
          _shownPower = null;
          _shownTemp = null;
          _shownMode = null;
          _shownFanRate = null;
          _shownFanDir = null;
        });
      }
    }
  }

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
    await _send(
      () => _api.setControl(
        setTempDelta: delta,
        tempStep: widget.aircon.tempStep,
      ),
    );
  }

  /// Called when the slider handle is released: sets the temp to [temp].
  Future<void> _setTemp(double temp) async {
    if (_busy) return;
    await _send(
      () => _api.setControl(setTemp: temp, tempStep: widget.aircon.tempStep),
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

  /// Called when a mode is picked in the mode row: switches the aircon to
  /// [mode]. The row closes itself when a button is pressed.
  Future<void> _setMode(String mode) async {
    if (_busy) return;
    final previousMode = _shownMode;

    setState(() => _shownMode = mode);
    await _send(
      () => _api.setControl(mode: mode),
      restore: () => _shownMode = previousMode,
    );
  }

  /// Called when a fan rate is picked: sets the aircon's fan rate.
  Future<void> _setFanRate(String rate) async {
    if (_busy) return;
    final previousRate = _shownFanRate;

    setState(() => _shownFanRate = rate);
    await _send(
      () => _api.setControl(fanRate: rate),
      restore: () => _shownFanRate = previousRate,
    );
  }

  /// Called when a fan direction is picked: sets the aircon's fan direction.
  Future<void> _setFanDir(String dir) async {
    if (_busy) return;
    final previousDir = _shownFanDir;

    setState(() => _shownFanDir = dir);
    await _send(
      () => _api.setControl(fanDir: dir),
      restore: () => _shownFanDir = previousDir,
    );
  }

  // A small monitor reading: the value and unit, followed by an icon.
  Widget _monitorRow(BuildContext context, IconData icon, String value) {
    final style = Theme.of(context).textTheme.bodySmall;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: style),
        const SizedBox(width: 4),
        Icon(icon, size: 14),
      ],
    );
  }

  /// A button showing the [current] code (or the raw code if unknown).
  /// Tapping it opens a row, shown over the other widgets right of the
  /// button, with the other [codes] to choose from. A tap anywhere else
  /// closes it.
  Widget _buildChoiceMenu({
    required MenuController controller,
    required List<String> codes,
    required String? current,
    required Display display,
    required String fallbackTooltip,
    required void Function(String code) onPick,
  }) {
    final shown = display(current);

    return MenuAnchor(
      controller: controller,
      alignmentOffset: const Offset(40, -40),
      style: const MenuStyle(padding: WidgetStatePropertyAll(EdgeInsets.zero)),
      menuChildren: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final code in codes)
              if (code != current)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(display(code)!.icon),
                  tooltip: display(code)!.name,
                  onPressed: _busy
                      ? null
                      : () {
                          controller.close();
                          onPick(code);
                        },
                ),
          ],
        ),
      ],
      child: IconButton(
        visualDensity: VisualDensity.compact,
        icon: shown != null
            ? Icon(shown.icon, size: 24)
            : Text(current ?? '...'),
        tooltip: shown?.name ?? fallbackTooltip,
        onPressed: _busy || _info == null
            ? null
            : () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The widgets are always shown, with the last known values (or
    // placeholders before the first load). A reload error is displayed over
    // them.
    return Stack(
      alignment: Alignment.center,
      children: [_buildContent(context), _buildErrorOverlay(context)],
    );
  }

  /// The reload error, centered over the panel. Touches go through it, so
  /// the buttons below stay usable.
  Widget _buildErrorOverlay(BuildContext context) {
    final error = _infoError ?? _monitorError;
    if (error == null) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    return Positioned.fill(
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.errorContainer.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Error: $error',
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
        ),
      ),
    );
  }

  /// Formats a temp step for display: `1` or `0.5`.
  static String _formatStep(double step) =>
      step.toString().replaceAll('.0', '');

  Widget _buildContent(BuildContext context) {
    final info = _info;

    // The temp can't be changed while a change is in progress, or
    // when the aircon reports no numeric set temp (e.g. fan mode, or
    // nothing loaded yet).
    final canChange = !_busy && double.tryParse(info?.setTemp ?? '') != null;

    final isOn = _shownPower ?? info?.power == '1';
    final currentMode = _shownMode ?? info?.mode;

    // Slider position: the value being set, else the aircon's set temp.
    // Clamped, as the aircon's range can differ from the slider's, and
    // snapped to the step, so it always sits on a slider division.
    final step = widget.aircon.tempStep;
    final sliderTemp =
        ((_shownTemp ?? double.tryParse(info?.setTemp ?? '') ?? minTemp) / step)
            .round() *
        step;
    final clampedSliderTemp = sliderTemp.clamp(minTemp, maxTemp);

    final monitor = _monitor;
    final rawRoomTemp = monitor?.rawRoomTemp;
    final String roomTemp;
    if (monitor == null) {
      roomTemp = _monitorError == null ? '...' : '--';
    } else if (rawRoomTemp == null) {
      roomTemp = '--';
    } else {
      roomTemp = (rawRoomTemp - roomTempOffset).toStringAsFixed(1);
    }

    String monitorValue(double? value) {
      if (value == null) {
        return monitor == null && _monitorError == null ? '...' : '--';
      }
      return value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);
    }

    // Reload button, disabled and showing a loader while reloading.
    // Using an IconButton in both states keeps the same footprint.
    final reloadButton = IconButton(
      icon: _reloading
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 3),
            )
          : const Icon(Icons.refresh),
      tooltip: 'Reload',
      // 4 px padding around the icon; the minimum size and the tap target
      // padding are removed, otherwise they would keep the button at 40/48 px.
      style: IconButton.styleFrom(
        padding: const EdgeInsets.all(4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: _reloading ? null : () => _reload(force: true),
    );

    // Fixed width (the width of the -/slider/+ row), so the three cells
    // above it can share it.
    return SizedBox(
      width: 296,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Three cells: the side cells are 3/4 as wide as the center one,
          // which keeps the center cell centered.
          // IntrinsicHeight gives the cells the height of the tallest one, so
          // the right cell can center its readings vertically.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left cell: power and mode, side by side.
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          // Power button: outlined when off, filled when the
                          // aircon is on.
                          IconButton.outlined(
                            isSelected: isOn,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.power_settings_new),
                            style: isOn
                                ? IconButton.styleFrom(
                                    backgroundColor: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                    foregroundColor: Theme.of(context)
                                        .colorScheme
                                        .onPrimary,
                                  )
                                : null,
                            tooltip: isOn ? 'Power off' : 'Power on',
                            onPressed: _busy || info == null
                                ? null
                                : () => _togglePower(info),
                          ),

                          // Mode button, or the raw value if the mode is unknown.
                          _buildChoiceMenu(
                            controller: _modeMenu,
                            codes: selectableModes,
                            current: currentMode,
                            display: modeDisplay,
                            fallbackTooltip: 'Mode',
                            onPick: _setMode,
                          ),
                        ],
                      ),

                      // Fan info: the fan icon, then the fan rate and the fan
                      // direction buttons.
                      SizedBox(
                        width: 88,
                        child: Column(
                          children: [
                            const Icon(Symbols.mode_fan, size: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                _buildChoiceMenu(
                                  controller: _fanRateMenu,
                                  codes: selectableFanRates,
                                  current: _shownFanRate ?? info?.fanRate,
                                  display: fanRateDisplay,
                                  fallbackTooltip: 'Fan rate',
                                  onPick: _setFanRate,
                                ),
                                _buildChoiceMenu(
                                  controller: _fanDirMenu,
                                  codes: selectableFanDirs,
                                  current: _shownFanDir ?? info?.fanDir,
                                  display: fanDirDisplay,
                                  fallbackTooltip: 'Fan direction',
                                  onPick: _setFanDir,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Center cell: name and temps.
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        widget.aircon.name,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 16),

                      // Room temp: thermometer icon, then the value and unit.
                      if (widget.settings.showRoomTemp) ...[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.thermostat, size: 16),
                            Text('$roomTemp °C'),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Set temp: big value followed by a small unit. Both are
                      // in the same text, so they share the same baseline.
                      Text.rich(
                        TextSpan(
                          text: info?.setTemp ?? '...',
                          style: Theme.of(context).textTheme.headlineLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                          children: [
                            TextSpan(
                              text: ' °C',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Right cell: reload and monitor readings.
                Expanded(
                  flex: 3,
                  child: Column(
                    children: [
                      // Reload button, top right.
                      Align(alignment: Alignment.topRight, child: reloadButton),

                      // Readings, right-aligned and vertically centered in the
                      // space below the reload button.
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              // Each reading: value and unit, then the icon.
                              if (widget.settings.showOutdoorTemp)
                                _monitorRow(
                                  context,
                                  Icons.chalet,
                                  '${monitorValue(monitor?.outsideTemp)} °C',
                                ),
                              if (widget.settings.showCompressorFreq)
                                _monitorRow(
                                  context,
                                  Icons.heat_pump,
                                  '${monitorValue(monitor?.compressorFreq)} Hz',
                                ),
                              if (widget.settings.showHeatExchangerTemp)
                                _monitorRow(
                                  context,
                                  Icons.reorder,
                                  '${monitorValue(monitor?.heatExchangerTemp)} °C',
                                ),
                              if (widget.settings.showFanSpeed)
                                _monitorRow(
                                  context,
                                  Icons.wind_power,
                                  monitorValue(monitor?.fan),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // -/+ buttons to change the set temp by one step (0.5 or 1 degree),
          // with a slider in between.
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton.filled(
                icon: const Icon(Icons.remove),
                tooltip: '-${_formatStep(step)}°',
                onPressed: canChange ? () => _changeTemp(-step) : null,
              ),
              SizedBox(
                width: 200,
                child: Slider(
                  value: clampedSliderTemp,
                  min: minTemp,
                  max: maxTemp,
                  divisions: ((maxTemp - minTemp) / step).round(),
                  label: clampedSliderTemp.toStringAsFixed(step == 1 ? 0 : 1),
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
                tooltip: '+${_formatStep(step)}°',
                onPressed: canChange ? () => _changeTemp(step) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
