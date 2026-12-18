import 'dart:async';

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'aircon.dart';
import 'app_settings.dart';
import 'daikin_api.dart';
import 'spinning_fan_icon.dart';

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
      return (icon: Symbols.cool_to_dry, name: 'Dry');
    case '3':
      return (icon: Icons.ac_unit, name: 'Cool');
    case '4':
      return (icon: Icons.wb_sunny, name: 'Heat');
    case '6':
      return (icon: Symbols.mode_fan, name: 'Fan');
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
      return (
        icon: Symbols.park,
        name: 'Silence',
      ); // other possible icons: snooze, dark mode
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

/// Bits of the fan direction (`f_dir`) code: 0 is no swing, 1 vertical swing,
/// 2 horizontal swing, 3 both.
const verticalSwingBit = 1;
const horizontalSwingBit = 2;

/// Fan rate codes the user can select, in display order: auto, silence, then
/// levels 1 to 5.
const selectableFanRates = ['A', 'B', '3', '4', '5', '6', '7'];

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

/// Lays out the two parts of an [AirconPanel]: the controls [panel] and the
/// monitor [readings] (one row) and the reload [error] line (empty if none),
/// both to be shown under the panel.
typedef AirconLayoutBuilder = Widget Function(
  BuildContext context,
  Widget panel,
  Widget readings,
  Widget error,
);

/// Shows and controls one aircon.
class AirconPanel extends StatefulWidget {
  final Aircon aircon;
  final AppSettings settings;
  final ReloadController reload;

  // Lets the parent place the readings outside of the panel's frame.
  final AirconLayoutBuilder builder;

  const AirconPanel({
    super.key,
    required this.aircon,
    required this.settings,
    required this.reload,
    required this.builder,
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

  // Set temp chosen by the user, shown until the next refresh. null means:
  // show the value read from the aircon.
  double? _shownTemp;

  // Mode chosen by the user, shown until the next refresh. null means: show
  // the value read from the aircon.
  String? _shownMode;

  // Fan rate and direction chosen by the user, shown until the next refresh.
  // null means: show the value read from the aircon.
  String? _shownFanRate;
  String? _shownFanDir;

  // Open and close the popup rows of selectable modes and fan rates.
  final _modeMenu = MenuController();
  final _fanRateMenu = MenuController();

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
      await _reloadControl();
      await _reloadMonitor();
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
            .showSnackBar(SnackBar(content: Text('Error: ${describeError(e)}')));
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
  Future<void> _changeTemp(ControlInfo info, double delta) async {
    if (_busy) return;
    final currentTemp = _shownTemp ?? double.parse(info.setTemp);

    setState(() => _shownTemp = currentTemp + delta);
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

  /// The swing bits of a fan direction code (0 if the code is unknown).
  int _swingBits(String? dir) => int.tryParse(dir ?? '') ?? 0;

  /// Called by the swing buttons: flips the [bit] (vertical or horizontal)
  /// of the aircon's fan direction, and keeps the other one unchanged.
  Future<void> _toggleSwing(int bit) async {
    if (_busy) return;
    final previousDir = _shownFanDir;
    final newDir = (_swingBits(_shownFanDir ?? _info?.fanDir) ^ bit).toString();

    setState(() => _shownFanDir = newDir);
    await _send(
      () => _api.setControl(fanDir: newDir),
      restore: () => _shownFanDir = previousDir,
    );
  }

  /// An on/off button: outlined when off, highlighted when [isOn].
  Widget _buildToggleButton({
    required IconData icon,
    required String tooltip,
    required bool isOn,
    required VoidCallback onToggle,
  }) {
    return IconButton(
      icon: Icon(icon),
      tooltip: tooltip,
      isSelected: isOn,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        backgroundColor: isOn
            ? Theme.of(context).colorScheme.primaryContainer
            : null,
        // Same border as IconButton.outlined.
        side: isOn
            ? null
            : BorderSide(color: Theme.of(context).colorScheme.outline),
      ),
      onPressed: _busy || _info == null ? null : onToggle,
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
      child: IconButton.filledTonal(
        icon: shown != null ? Icon(shown.icon) : Text(current ?? '...'),
        tooltip: shown?.name ?? fallbackTooltip,
        visualDensity: VisualDensity.compact,
        onPressed: _busy || _info == null
            ? null
            : () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The widgets are always shown, with the last known values (or
    // placeholders before the first load). A reload error is displayed under
    // the readings.
    return widget.builder(
      context,
      _buildContent(context),
      _buildReadings(context),
      _buildError(context),
    );
  }

  /// One row of readings: room temp, heat exchanger temp and fan speed on the
  /// left; compressor frequency and outdoor temp on the right.
  Widget _buildReadings(BuildContext context) {
    final monitor = _monitor;
    final settings = widget.settings;

    final String roomTemp;
    final rawRoomTemp = monitor?.rawRoomTemp;
    if (rawRoomTemp != null) {
      roomTemp = (rawRoomTemp - widget.aircon.roomTempOffset).toStringAsFixed(
        1,
      );
    } else {
      roomTemp = _placeholder;
    }

    String value(double? v) {
      if (v == null) return _placeholder;
      return v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1);
    }

    final style = Theme.of(context).textTheme.bodySmall;

    // An icon followed by the value and unit.
    Widget reading(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14),
        const SizedBox(width: 2),
        Text(text, style: style),
      ],
    );

    return Row(
      // Space between readings only, none at the edges.
      spacing: 5,
      children: [
        // Left aligned.
        if (settings.showRoomTemp) reading(Icons.thermostat, '$roomTemp °C'),
        if (settings.showHeatExchangerTemp)
          reading(Icons.reorder, '${value(monitor?.heatExchangerTemp)} °C'),
        if (settings.showFanSpeed)
          reading(Symbols.mode_fan, value(monitor?.fan)),

        const Spacer(),

        // Right aligned.
        if (settings.showCompressorFreq)
          reading(Symbols.hvac, '${value(monitor?.compressorFreq)} Hz'),
        if (settings.showOutdoorTemp)
          reading(Icons.chalet, '${value(monitor?.outsideTemp)} °C'),
      ],
    );
  }

  // The aircon operates when both the fan and the compressor are running.
  // lowest fan speed: silence is around 65. but when idle the fan is running at a low speed from time to time (around 35).
  bool get _isOperating =>
      (_monitor?.fan ?? 0) > 40 && (_monitor?.compressorFreq ?? 0) > 2;

  // Shown instead of a reading: "..." while loading, "--" if unavailable.
  String get _placeholder =>
      _monitor == null && _monitorError == null ? '...' : '--';

  /// The reload error, as a short text line (2 lines max) with an error
  /// background, shown under the readings.
  Widget _buildError(BuildContext context) {
    final error = _infoError ?? _monitorError;
    if (error == null) return const SizedBox.shrink();

    debugPrint(error.toString());

    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          'Error: ${describeError(error)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: colors.onErrorContainer,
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

    // Swing buttons state, from the shown (or read) fan direction.
    final swingBits = _swingBits(_shownFanDir ?? info?.fanDir);
    final verticalOn = swingBits & verticalSwingBit != 0;
    final horizontalOn = swingBits & horizontalSwingBit != 0;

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

    // Reload button, showing a loader while reloading or sending a command.
    // Using an IconButton in both states keeps the same footprint.
    // The icon and the loader share the same box. The loader is inset to
    // match the empty margin around the refresh glyph, otherwise it looks
    // bigger than the icon.
    const reloadIconSize = 20.0;

    // Faded color, so the reload control stays discreet.
    final reloadColor = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.3);
    final reloadButton = IconButton(
      color: reloadColor,
      icon: SizedBox.square(
        dimension: reloadIconSize,
        child: _reloading || _busy
            ? Padding(
                padding: const EdgeInsets.all(2.5),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: reloadColor,
                ),
              )
            : const FittedBox(child: Icon(Icons.refresh)),
      ),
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

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Three cells: the side cells are 3/4 as wide as the center one,
        // which keeps the center cell centered.
        // IntrinsicHeight gives the cells the height of the tallest one.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left cell: fan info, the fan icon, then the fan rate and the
              // fan direction buttons.
              Expanded(
                flex: 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // A disabled button, so the icon takes exactly the
                        // same space as the buttons, but keeps the normal
                        // icon color. It spins while the aircon operates.
                        IconButton(
                          icon: SpinningFanIcon(spinning: _isOperating),
                          visualDensity: VisualDensity.compact,
                          onPressed: null,
                        ),
                        // FAN rate/speed
                        _buildChoiceMenu(
                          controller: _fanRateMenu,
                          codes: selectableFanRates,
                          current: _shownFanRate ?? info?.fanRate,
                          display: fanRateDisplay,
                          fallbackTooltip: 'Fan rate',
                          onPick: _setFanRate,
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // FAN Vertical swing
                        _buildToggleButton(
                          icon: Symbols.height,
                          tooltip: 'Vertical swing',
                          isOn: verticalOn,
                          onToggle: () => _toggleSwing(verticalSwingBit),
                        ),
                        // FAN Horizontal swing
                        _buildToggleButton(
                          icon: Symbols.arrow_range,
                          tooltip: 'Horizontal swing',
                          isOn: horizontalOn,
                          onToggle: () => _toggleSwing(horizontalSwingBit),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Center cell: name and temps.
              Expanded(
                flex: 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      widget.aircon.name,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 16),

                    // Set temp: big value followed by a small unit. Both are
                    // in the same text, so they share the same baseline.
                    Text.rich(
                      TextSpan(
                        text: _shownTemp?.toStringAsFixed(1) ??
                            info?.setTemp ??
                            '...',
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

              // Right cell: mode and power buttons on top, reload button
              // below them.
              Expanded(
                flex: 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Mode button, or the raw value if the mode is
                        // unknown.
                        _buildChoiceMenu(
                          controller: _modeMenu,
                          codes: selectableModes,
                          current: currentMode,
                          display: modeDisplay,
                          fallbackTooltip: 'Mode',
                          onPick: _setMode,
                        ),

                        // Power button: outlined when off, filled when the
                        // aircon is on.
                        IconButton.outlined(
                          isSelected: isOn,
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
                      ],
                    ),

                    // The reload button is smaller than the power button:
                    // center it in a box of the same size, so they align.
                    SizedBox.square(
                      dimension: 48,
                      child: Center(child: reloadButton),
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
          children: [
            IconButton.filled(
              icon: const Icon(Icons.remove),
              tooltip: '-${_formatStep(step)}°',
              onPressed: canChange && info != null
                  ? () => _changeTemp(info, -step)
                  : null,
            ),
            Expanded(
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
              onPressed: canChange && info != null
                  ? () => _changeTemp(info, step)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}
