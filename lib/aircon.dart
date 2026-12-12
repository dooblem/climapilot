/// An aircon configured by the user.
class Aircon {
  /// Stable identifier, kept when the name or host is edited.
  final String id;
  final String name;
  final String host;

  /// Whether the set temp moves in 0.5 degree steps instead of whole degrees.
  final bool halfDegree;

  const Aircon({
    required this.id,
    required this.name,
    required this.host,
    this.halfDegree = false,
  });

  /// Step of the set temp, in degrees.
  double get tempStep => halfDegree ? 0.5 : 1;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'halfDegree': halfDegree,
  };

  factory Aircon.fromJson(Map<String, dynamic> json) => Aircon(
    id: json['id'] as String,
    name: json['name'] as String,
    host: json['host'] as String,
    halfDegree: json['halfDegree'] as bool? ?? false,
  );
}
