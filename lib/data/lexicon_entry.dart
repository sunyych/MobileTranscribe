class LexiconEntry {
  LexiconEntry({
    this.id,
    required this.pattern,
    required this.replacement,
    this.priority = 0,
  });

  final int? id;
  final String pattern;
  final String replacement;
  final int priority;

  factory LexiconEntry.fromMap(Map<String, Object?> map) {
    return LexiconEntry(
      id: map['id'] as int?,
      pattern: map['pattern']! as String,
      replacement: map['replacement']! as String,
      priority: (map['priority'] as int?) ?? 0,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'pattern': pattern,
      'replacement': replacement,
      'priority': priority,
    };
  }
}
