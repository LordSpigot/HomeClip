import 'hlc.dart';

enum ClipKind { text, image, video, file }

class ClipItem {
  const ClipItem({
    required this.id,
    required this.kind,
    required this.createdAt,
    required this.createdHlc,
    required this.revisionHlc,
    required this.originDeviceId,
    this.text,
    this.fileName,
    this.mimeType,
    this.sizeBytes = 0,
    this.localFileName,
    this.deletedAt,
    this.sha256,
    this.savedBy,
    this.savedByName,
    this.copiedBy,
    this.copiedByName,
    this.pinned = false,
  });

  final String id;
  final ClipKind kind;
  final DateTime createdAt;
  final String createdHlc;
  final String revisionHlc;
  final String originDeviceId;
  final String? text;
  final String? fileName;
  final String? mimeType;
  final int sizeBytes;
  final String? localFileName;
  final DateTime? deletedAt;

  /// SHA-256 of the file content (hex), set when the file is added (0.9.1+).
  /// Receivers verify it, so a mixed-up or truncated transfer can never end
  /// up shown as this entry. null for texts and for older entries.
  final String? sha256;

  /// Device that automatically saved this file to its Downloads/Gallery
  /// first (0.10+). Synced, so every other device skips the automatic save
  /// ("only the first receiving device saves").
  final String? savedBy;
  final String? savedByName;

  /// Device that put this entry into its clipboard automatically first
  /// (0.15+). Synced like [savedBy]: only the first receiving device takes
  /// it into its clipboard, the others leave theirs alone.
  final String? copiedBy;
  final String? copiedByName;

  /// Pinned entries stay on top and are never removed by automatic
  /// cleanup (0.12+, synced to all devices).
  final bool pinned;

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
    String? revisionHlc,
    String? savedBy,
    String? savedByName,
    String? copiedBy,
    String? copiedByName,
    bool? pinned,
  }) {
    return ClipItem(
      id: id,
      kind: kind,
      createdAt: createdAt,
      createdHlc: createdHlc,
      revisionHlc: revisionHlc ?? this.revisionHlc,
      originDeviceId: originDeviceId,
      text: text ?? this.text,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      localFileName:
          clearLocalFileName ? null : (localFileName ?? this.localFileName),
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      sha256: sha256,
      savedBy: savedBy ?? this.savedBy,
      savedByName: savedByName ?? this.savedByName,
      copiedBy: copiedBy ?? this.copiedBy,
      copiedByName: copiedByName ?? this.copiedByName,
      pinned: pinned ?? this.pinned,
    );
  }

  Map<String, dynamic> toJson({
    bool includeLocal = true,
    bool includeText = true,
  }) =>
      {
        'id': id,
        'kind': kind.name,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'createdHlc': createdHlc,
        'revisionHlc': revisionHlc,
        'originDeviceId': originDeviceId,
        if (includeText && text != null) 'text': text,
        if (fileName != null) 'fileName': fileName,
        if (mimeType != null) 'mimeType': mimeType,
        'sizeBytes': sizeBytes,
        if (includeLocal && localFileName != null) 'localFileName': localFileName,
        if (deletedAt != null) 'deletedAt': deletedAt!.toUtc().toIso8601String(),
        if (sha256 != null) 'sha256': sha256,
        if (savedBy != null) 'savedBy': savedBy,
        if (savedByName != null) 'savedByName': savedByName,
        if (copiedBy != null) 'copiedBy': copiedBy,
        if (copiedByName != null) 'copiedByName': copiedByName,
        if (pinned) 'pinned': true,
      };

  Map<String, dynamic> toNetworkJson() => {
        ...toJson(includeLocal: false, includeText: true),
        'hasPayload': hasLocalPayload,
      };

  factory ClipItem.fromJson(Map<String, dynamic> json) {
    final createdAt = DateTime.parse(json['createdAt'] as String);
    final originDeviceId = json['originDeviceId'] as String;
    final deletedAt = json['deletedAt'] == null
        ? null
        : DateTime.parse(json['deletedAt'] as String);
    final createdHlc = json['createdHlc'] as String? ??
        HlcStamp.legacy(createdAt, originDeviceId);
    final revisionHlc = json['revisionHlc'] as String? ??
        HlcStamp.legacy(deletedAt ?? createdAt, originDeviceId);

    return ClipItem(
      id: json['id'] as String,
      kind: ClipKind.values.byName(json['kind'] as String),
      createdAt: createdAt,
      createdHlc: createdHlc,
      revisionHlc: revisionHlc,
      originDeviceId: originDeviceId,
      text: json['text'] as String?,
      fileName: json['fileName'] as String?,
      mimeType: json['mimeType'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      localFileName: json['localFileName'] as String?,
      deletedAt: deletedAt,
      sha256: json['sha256'] as String?,
      savedBy: json['savedBy'] as String?,
      savedByName: json['savedByName'] as String?,
      copiedBy: json['copiedBy'] as String?,
      copiedByName: json['copiedByName'] as String?,
      pinned: json['pinned'] == true,
    );
  }
}
