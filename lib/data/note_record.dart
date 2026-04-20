class NoteRecord {
  NoteRecord({
    this.id,
    required this.title,
    required this.body,
    required this.tags,
    required this.source,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Null only before insert; always set when loaded from DB.
  final int? id;
  final String title;
  final String body;
  final String tags;
  final String source;
  final DateTime createdAt;
  final DateTime updatedAt;

  List<String> get tagList {
    if (tags.trim().isEmpty) {
      return const [];
    }
    return tags
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  factory NoteRecord.fromMap(Map<String, Object?> map) {
    return NoteRecord(
      id: map['id']! as int,
      title: map['title']! as String,
      body: map['body']! as String,
      tags: map['tags']! as String,
      source: map['source']! as String,
      createdAt: DateTime.parse(map['created_at']! as String),
      updatedAt: DateTime.parse(map['updated_at']! as String),
    );
  }

  Map<String, Object?> toMap({required bool forInsert}) {
    final m = <String, Object?>{
      'title': title,
      'body': body,
      'tags': tags,
      'source': source,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
    if (id != null) {
      m['id'] = id;
    }
    return m;
  }

  NoteRecord copyWith({
    int? id,
    String? title,
    String? body,
    String? tags,
    String? source,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return NoteRecord(
      id: id ?? this.id,
      title: title ?? this.title,
      body: body ?? this.body,
      tags: tags ?? this.tags,
      source: source ?? this.source,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
