enum PackageChangeType {
  added,
  removed,
  changed,
}

class PackageChangeEvent {
  final PackageChangeType type;
  final String packageName;

  const PackageChangeEvent({
    required this.type,
    required this.packageName,
  });

  factory PackageChangeEvent.fromMap(Map<dynamic, dynamic> map) {
    final rawType = map['type'] as String? ?? 'changed';
    final type = switch (rawType) {
      'added' => PackageChangeType.added,
      'removed' => PackageChangeType.removed,
      _ => PackageChangeType.changed,
    };
    return PackageChangeEvent(
      type: type,
      packageName: map['packageName'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PackageChangeEvent &&
          runtimeType == other.runtimeType &&
          type == other.type &&
          packageName == other.packageName;

  @override
  int get hashCode => Object.hash(type, packageName);

  @override
  String toString() => 'PackageChangeEvent($type, $packageName)';
}
