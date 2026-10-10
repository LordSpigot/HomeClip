import 'clip_item.dart';
import 'hlc.dart';

class MergePolicy {
  const MergePolicy._();

  static bool incomingWins(ClipItem? current, ClipItem incoming) {
    if (current == null) return true;
    return HlcStamp.compareEncoded(
          incoming.revisionHlc,
          current.revisionHlc,
        ) >
        0;
  }
}
