import 'dart:convert';

class UrlHistoryEntry {
  final String id;
  final String url;
  final String? title;
  final DateTime visitedAt;
  final String? profileId;
  final bool isFavorite;

  const UrlHistoryEntry({
    required this.id,
    required this.url,
    this.title,
    required this.visitedAt,
    this.profileId,
    this.isFavorite = false,
  });

  UrlHistoryEntry copyWith({
    String? id,
    String? url,
    String? title,
    DateTime? visitedAt,
    String? profileId,
    bool? isFavorite,
  }) {
    return UrlHistoryEntry(
      id: id ?? this.id,
      url: url ?? this.url,
      title: title ?? this.title,
      visitedAt: visitedAt ?? this.visitedAt,
      profileId: profileId ?? this.profileId,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        'visitedAt': visitedAt.toIso8601String(),
        'profileId': profileId,
        'isFavorite': isFavorite,
      };

  factory UrlHistoryEntry.fromJson(Map<String, dynamic> j) => UrlHistoryEntry(
        id: j['id'] as String,
        url: j['url'] as String,
        title: j['title'] as String?,
        visitedAt: DateTime.tryParse(j['visitedAt'] as String? ?? '') ?? DateTime.now(),
        profileId: j['profileId'] as String?,
        isFavorite: j['isFavorite'] as bool? ?? false,
      );

  String toJsonString() => jsonEncode(toJson());

  factory UrlHistoryEntry.fromJsonString(String s) =>
      UrlHistoryEntry.fromJson(jsonDecode(s) as Map<String, dynamic>);
}
