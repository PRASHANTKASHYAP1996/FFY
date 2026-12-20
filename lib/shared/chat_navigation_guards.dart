import 'package:flutter/animation.dart';

class ActiveChatSessionTracker {
  ActiveChatSessionTracker._();

  static final ActiveChatSessionTracker instance = ActiveChatSessionTracker._();

  // Counts open screens per chat. A chat screen that replaces another for
  // the same chat opens before the old one closes; a plain "last opened"
  // value got wiped by that late close, and the new-message banner then
  // showed inside the open chat.
  final Map<String, int> _openCounts = <String, int>{};

  void markVisible(String sessionId) {
    final safeSessionId = sessionId.trim();
    if (safeSessionId.isEmpty) return;
    _openCounts[safeSessionId] = (_openCounts[safeSessionId] ?? 0) + 1;
  }

  void clearVisible(String sessionId) {
    final safeSessionId = sessionId.trim();
    if (safeSessionId.isEmpty) return;
    final next = (_openCounts[safeSessionId] ?? 0) - 1;
    if (next <= 0) {
      _openCounts.remove(safeSessionId);
    } else {
      _openCounts[safeSessionId] = next;
    }
  }

  bool isActive(String sessionId) {
    final safeSessionId = sessionId.trim();
    return safeSessionId.isNotEmpty && (_openCounts[safeSessionId] ?? 0) > 0;
  }
}

bool shouldHandleDirectionMismatchInUi({
  required bool directionMatchesRequested,
}) {
  return !directionMatchesRequested;
}

bool shouldShowChatComposerForBootstrap({
  required bool bootstrapping,
  required bool hasBootstrapError,
}) {
  return !bootstrapping && !hasBootstrapError;
}

bool isChatRouteTransitionActive({
  required bool navigatingAway,
  required bool hasRoute,
  required bool routeIsCurrent,
  required AnimationStatus? primaryStatus,
  required AnimationStatus? secondaryStatus,
}) {
  if (navigatingAway) return true;
  if (!hasRoute) return false;
  if (!routeIsCurrent) return true;

  final primaryBusy =
      primaryStatus != null && primaryStatus != AnimationStatus.completed;
  final secondaryBusy =
      secondaryStatus != null && secondaryStatus != AnimationStatus.dismissed;

  return primaryBusy || secondaryBusy;
}

bool selectedListenerMatchesStoredDirection({
  required String selectedListenerId,
  required String actualListenerId,
}) {
  final safeSelectedListenerId = selectedListenerId.trim();
  final safeActualListenerId = actualListenerId.trim();
  if (safeSelectedListenerId.isEmpty || safeActualListenerId.isEmpty) {
    return false;
  }
  return safeSelectedListenerId == safeActualListenerId;
}

bool isSafeChatPushDirection({
  required String speakerId,
  required String listenerId,
  required String actualListenerId,
  required String myUid,
}) {
  final safeSpeakerId = speakerId.trim();
  final safeListenerId = listenerId.trim();
  final safeActualListenerId = actualListenerId.trim();
  final safeMyUid = myUid.trim();

  if (safeSpeakerId.isEmpty || safeListenerId.isEmpty) return false;
  if (safeSpeakerId == safeListenerId) return false;
  if (safeActualListenerId.isEmpty) return false;
  if (safeMyUid.isEmpty) return false;
  if (safeMyUid != safeSpeakerId && safeMyUid != safeListenerId) return false;
  if (safeListenerId != safeActualListenerId) return false;

  return true;
}
