import 'package:material_ui/material_ui.dart';

/// Seed colors offered for the app's color theme.
enum ColorSeed {
  baseline('M3 Baseline', Color(0xff6750a4)),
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

  /// Material 3 theme generated from this seed color.
  ThemeData theme(Brightness brightness) => ThemeData(
    useMaterial3: true,
    colorSchemeSeed: color,
    brightness: brightness,
  );
}

/// An aircon configured by the user.
class Aircon {
  /// Room temp offset of aircons that don't set one.
  static const double defaultRoomTempOffset = 4;

  /// Stable identifier, kept when the name or host is edited.
  final String id;
  final String name;
  final String host;

  /// A disabled aircon is hidden from the main page and never contacted.
  final bool enabled;

  /// Whether the set temp moves in 0.5 degree steps instead of whole degrees.
  final bool halfDegree;

  /// Offset subtracted from the monitor's raw room temp to get the room temp.
  final double roomTempOffset;

  /// Seed of the color theme of this aircon's panel.
  final ColorSeed colorSeed;

  const Aircon({
    required this.id,
    required this.name,
    required this.host,
    this.enabled = true,
    this.halfDegree = false,
    this.roomTempOffset = defaultRoomTempOffset,
    this.colorSeed = ColorSeed.baseline,
  });

  /// Step of the set temp, in degrees.
  double get tempStep => halfDegree ? 0.5 : 1;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'enabled': enabled,
    'halfDegree': halfDegree,
    'roomTempOffset': roomTempOffset,
    // Saved by name, so reordering the enum doesn't change a saved choice.
    'colorSeed': colorSeed.name,
  };

  factory Aircon.fromJson(Map<String, dynamic> json) => Aircon(
    id: json['id'] as String,
    name: json['name'] as String,
    host: json['host'] as String,
    enabled: json['enabled'] as bool? ?? true,
    halfDegree: json['halfDegree'] as bool? ?? false,
    roomTempOffset:
        (json['roomTempOffset'] as num?)?.toDouble() ?? defaultRoomTempOffset,
    colorSeed: ColorSeed.values.firstWhere(
      (seed) => seed.name == json['colorSeed'],
      orElse: () => ColorSeed.baseline,
    ),
  );
}
