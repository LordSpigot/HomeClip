enum ClipKind { text, image, video, file }

class ClipItem {
  const ClipItem({
    required this.id,
    required this.kind,
    required this.createdAt,
    required this.originDeviceId,
    this.text,
    this.fileName,
    this.mimeType,
    this.sizeBytes = 0,
    this.localFileName,
    this.deletedAt,
  });

  final String id;
  final ClipKind kind;
  final DateTime createdAt;
  final String originDeviceId;
  final String? text;
  final String? fileName;
  final String? mimeType;
  final int sizeBytes;
  final String? localFileName;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;
  bool get isText => kind == ClipKind.text;
  bool get hasLocalPayload => isText || localFileName != null;

  ClipItem copyWith({
    String? text,
    String? fileName,
    String? mimeType,
    int? sizeBytes,
    String? localFileName,
    bool clearLocalFileName = false,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return ClipItem(
      id: id,
      kind: kind,
      createdAt: createdAt,
      originDeviceId: originDeviceId,
      text: text ?? this.text,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      localFileName: clearLocalFileName ? null : (localFileName ?? this.localFileName),
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  Map<String, dynamic> toJson({bool includeLocal = true, bool includeText = true}) => {
        'id': id,
        'kind': kind.name,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'originDeviceId': originDeviceId,
        if (includeText && text != null) 'text': text,
        if (fileName != null) 'fileName': fileName,
        if (mimeType != null) 'mimeType': mimeType,
        'sizeBytes': sizeBytes,
        if (includeLocal && localFileName != null) 'localFileName': localFileName,
        if (deletedAt != null) 'deletedAt': deletedAt!.toUtc().toIso8601String(),
      };

  Map<String, dynamic> toNetworkJson() => {
        ...toJson(includeLocal: false, includeText: true),
        'hasPayload': hasLocalPayload,
      };

  factory ClipItem.fromJson(Map<String, dynamic> json) {
    return ClipItem(
      id: json['id'] as String,
      kind: ClipKind.values.byName(json['kind'] as String),
      createdAt: DateTime.parse(json['createdAt'] as String),
      originDeviceId: json['originDeviceId'] as String,
      text: json['text'] as String?,
      fileName: json['fileName'] as String?,
      mimeType: json['mimeType'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      localFileName: json['localFileName'] as String?,
      deletedAt: json['deletedAt'] == null
          ? null
          : DateTime.parse(json['deletedAt'] as String),
    );
  }
}
