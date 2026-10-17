import 'package:flutter/material.dart';

import '../models/clip_item.dart';

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// Calendar-day distance, immune to DST (23/25 h days).
int _daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;

/// "Heute 14:03", "Gestern 09:12" or "12.10. · 14:03".
String formatWhen(DateTime local, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final time = '${_two(local.hour)}:${_two(local.minute)}';
  final diff = _daysBetween(local, today);
  if (diff == 0) return 'Heute $time';
  if (diff == 1) return 'Gestern $time';
  final year = local.year == today.year ? '' : '${local.year}';
  return '${_two(local.day)}.${_two(local.month)}.$year · $time';
}

/// Section headings for the home list.
String dayBucket(DateTime local, {DateTime? now}) {
  final diff = _daysBetween(local, now ?? DateTime.now());
  if (diff <= 0) return 'Heute';
  if (diff == 1) return 'Gestern';
  if (diff < 7) return 'Diese Woche';
  if (diff < 31) return 'Diesen Monat';
  return 'Älter';
}

String kindLabel(ClipKind kind) => switch (kind) {
      ClipKind.text => 'Text',
      ClipKind.image => 'Bild',
      ClipKind.video => 'Video',
      ClipKind.file => 'Datei',
    };

String kindPlural(ClipKind kind) => switch (kind) {
      ClipKind.text => 'Texte',
      ClipKind.image => 'Bilder',
      ClipKind.video => 'Videos',
      ClipKind.file => 'Dateien',
    };

IconData kindIcon(ClipKind kind) => switch (kind) {
      ClipKind.text => Icons.notes_rounded,
      ClipKind.image => Icons.image_rounded,
      ClipKind.video => Icons.play_circle_rounded,
      ClipKind.file => Icons.description_rounded,
    };

/// Text that looks like a link gets a link icon in the list.
bool looksLikeUrl(String text) {
  if (text.length > 4096) return false;
  final t = text.trim();
  return !t.contains(RegExp(r'\s')) &&
      RegExp(r'^(https?://|www\.)', caseSensitive: false).hasMatch(t);
}
