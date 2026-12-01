/// An aircon configured by the user.
class Aircon {
  /// Stable identifier, kept when the name or host is edited.
  final String id;
  final String name;
  final String host;

  const Aircon({required this.id, required this.name, required this.host});

  Map<String, String> toJson() => {'id': id, 'name': name, 'host': host};

  factory Aircon.fromJson(Map<String, dynamic> json) => Aircon(
    id: json['id'] as String,
    name: json['name'] as String,
    host: json['host'] as String,
  );
}
