import 'package:material_ui/material_ui.dart';

import 'aircon.dart';
import 'app_settings.dart';
import 'daikin_api.dart';

/// Lists the configured aircons, with a button to add a new one.
class ManageAirconsPage extends StatelessWidget {
  final AppSettings settings;

  const ManageAirconsPage({super.key, required this.settings});

  void _edit(BuildContext context, Aircon? aircon) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AirconEditPage(settings: settings, aircon: aircon),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.light
          ? Colors.white
          : null,
      appBar: AppBar(title: const Text('Manage Aircons')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add aircon',
        onPressed: () => _edit(context, null),
        child: const Icon(Icons.add),
      ),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final aircons = settings.aircons;
          if (aircons.isEmpty) {
            return const Center(
              child: Text('No aircon yet. Tap + to add one.'),
            );
          }
          return ReorderableListView(
            // The drag handle is placed explicitly on each line.
            buildDefaultDragHandles: false,
            onReorderItem: settings.reorderAircons,
            children: [
              for (final (index, aircon) in aircons.indexed)
                ListTile(
                  key: ValueKey(aircon.id),
                  title: Text(aircon.name),
                  subtitle: Text(aircon.host),
                  trailing: ReorderableDragStartListener(
                    index: index,
                    child: const Icon(Icons.drag_handle),
                  ),
                  onTap: () => _edit(context, aircon),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Form to add a new aircon, or edit an existing one when [aircon] is set.
class AirconEditPage extends StatefulWidget {
  final AppSettings settings;
  final Aircon? aircon;

  const AirconEditPage({super.key, required this.settings, this.aircon});

  @override
  State<AirconEditPage> createState() => _AirconEditPageState();
}

class _AirconEditPageState extends State<AirconEditPage> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.aircon?.name);
  late final _host = TextEditingController(text: widget.aircon?.host);
  late final _roomTempOffset = TextEditingController(
    text: _formatOffset(
      widget.aircon?.roomTempOffset ?? Aircon.defaultRoomTempOffset,
    ),
  );
  late ColorSeed _colorSeed = widget.aircon?.colorSeed ?? ColorSeed.baseline;
  late bool _halfDegree = widget.aircon?.halfDegree ?? false;
  late bool _enabled = widget.aircon?.enabled ?? true;
  bool _testing = false;

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _roomTempOffset.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.settings.saveAircon(
      Aircon(
        // New aircons get a unique id; edited ones keep theirs.
        id:
            widget.aircon?.id ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        name: _name.text.trim(),
        host: _host.text.trim(),
        enabled: _enabled,
        halfDegree: _halfDegree,
        colorSeed: _colorSeed,
        roomTempOffset: _parseOffset(_roomTempOffset.text)!,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _test() async {
    if (_testing) return;

    setState(() => _testing = true);
    final api = DaikinApi(host: _host.text.trim());
    String controlResult;
    String monitorResult;

    try {
      try {
        await api.getControlInfo();
        controlResult = 'OK';
      } catch (error) {
        controlResult =
            'FAIL: ${describeError(error)}\n'
            'Your AirCon might not be supported.';
      }

      try {
        await api.getMonitorData();
        monitorResult = 'OK';
      } catch (error) {
        monitorResult = 'WARNING: ${describeError(error)}';
      }
    } finally {
      api.close();
      if (mounted) setState(() => _testing = false);
    }

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Test results'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'get_control_info',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              _testResultText(controlResult),
              const SizedBox(height: 16),
              const Text(
                'get_monitordata',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              _testResultText(monitorResult),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _testResultText(String result) {
    final (keyword, color) = switch (result) {
      'OK' => ('OK', Colors.green),
      _ when result.startsWith('FAIL:') => ('FAIL', Colors.red),
      _ when result.startsWith('WARNING:') => ('WARNING', Colors.orange),
      _ => ('', Colors.transparent),
    };
    if (keyword.isEmpty) return Text(result);

    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: keyword,
            style: TextStyle(fontWeight: FontWeight.bold, color: color),
          ),
          TextSpan(text: result.substring(keyword.length)),
        ],
      ),
    );
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete aircon?'),
        content: Text('"${widget.aircon!.name}" will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await widget.settings.deleteAircon(widget.aircon!.id);
    if (mounted) Navigator.of(context).pop();
  }

  /// Formats an offset without a useless ".0", e.g. `4` or `3.5`.
  static String _formatOffset(double offset) => offset == offset.roundToDouble()
      ? offset.toStringAsFixed(0)
      : offset.toString();

  /// Parses a number typed by the user, accepting a decimal comma.
  static double? _parseOffset(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  String? _validateOffset(String? value) {
    final required = _required(value);
    if (required != null) return required;
    return _parseOffset(value!) == null ? 'Invalid number' : null;
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Required' : null;

  /// Four dot-separated numbers, each from 0 to 255.
  static final _ipv4 = RegExp(
    r'^((25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(25[0-5]|2[0-4]\d|1?\d?\d)$',
  );

  String? _validateHost(String? value) {
    final required = _required(value);
    if (required != null) return required;
    return _ipv4.hasMatch(value!.trim()) ? null : 'Invalid IP address';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).brightness == Brightness.light
          ? Colors.white
          : null,
      appBar: AppBar(
        title: Text(widget.aircon == null ? 'Add aircon' : 'Edit aircon'),
        actions: [
          if (widget.aircon != null)
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: 'Delete',
              onPressed: _delete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              textInputAction: TextInputAction.next,
              validator: _required,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _host,
              decoration: const InputDecoration(
                labelText: 'IP address',
                hintText: '192.168.x.x',
              ),
              keyboardType: TextInputType.url,
              validator: _validateHost,
              onFieldSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _roomTempOffset,
              decoration: const InputDecoration(
                labelText: 'Room Temp Offset (°C)',
                helperText:
                    'Aircon temperature probe is usually hotter. '
                    'Offset subtracted to get the room temp.',
                helperMaxLines: 3,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              validator: _validateOffset,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Half degree set point'),
              subtitle: const Text(
                'Set this if you are sure your aircon supports half degree '
                'set points (like 19.5 °C).',
              ),
              value: _halfDegree,
              onChanged: (value) => setState(() => _halfDegree = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enabled'),
              value: _enabled,
              onChanged: (value) => setState(() => _enabled = value),
            ),
            const SizedBox(height: 8),

            // Color theme: one round swatch per seed color.
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Aircon Color Theme'),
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
                        icon: Icon(seed == _colorSeed ? Icons.check : null),
                        onPressed: () => setState(() => _colorSeed = seed),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _testing ? null : _test,
                    child: _testing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Test'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _save,
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
