/// An aircon configured by the user.
class Aircon {
  /// Room temp offset of aircons that don't set one.
  static const double defaultRoomTempOffset = 4;

  /// Stable identifier, kept when the name or host is edited.
  final String id;
  final String name;
  final String host;

  /// Whether the set temp moves in 0.5 degree steps instead of whole degrees.
  final bool halfDegree;

  /// Offset subtracted from the monitor's raw room temp to get the room temp.
  final double roomTempOffset;

  const Aircon({
    required this.id,
    required this.name,
    required this.host,
    this.halfDegree = false,
    this.roomTempOffset = defaultRoomTempOffset,
  });

  /// Step of the set temp, in degrees.
  double get tempStep => halfDegree ? 0.5 : 1;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'halfDegree': halfDegree,
    'roomTempOffset': roomTempOffset,
  };

  factory Aircon.fromJson(Map<String, dynamic> json) => Aircon(
    id: json['id'] as String,
    name: json['name'] as String,
    host: json['host'] as String,
    halfDegree: json['halfDegree'] as bool? ?? false,
    roomTempOffset:
        (json['roomTempOffset'] as num?)?.toDouble() ?? defaultRoomTempOffset,
  );
}
