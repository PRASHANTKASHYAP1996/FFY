import 'dart:async';
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/firestore_paths.dart';
import 'firestore_service.dart';

typedef CallEndSender = Future<void> Function(PendingCallEnd end);

/// A call that ended on this phone but not yet, for sure, on the server.
class PendingCallEnd {
  const PendingCallEnd({
    required this.uid,
    required this.callId,
    required this.seconds,
    required this.reason,
    required this.savedAtMs,
  });

  final String uid;
  final String callId;
  final int seconds;
  final String reason;
  final int savedAtMs;

  Map<String, Object> toJson() => <String, Object>{
        'uid': uid,
        'callId': callId,
        'seconds': seconds,
        'reason': reason,
        'savedAtMs': savedAtMs,
      };

  static PendingCallEnd? fromJson(Object? json) {
    if (json is! Map) return null;
    final uid = json['uid'];
    final callId = json['callId'];
    final seconds = json['seconds'];
    final reason = json['reason'];
    final savedAtMs = json['savedAtMs'];
    if (uid is! String || uid.isEmpty) return null;
    if (callId is! String || callId.isEmpty) return null;
    return PendingCallEnd(
      uid: uid,
      callId: callId,
      seconds: seconds is int ? seconds : 0,
      reason: reason is String ? reason : '',
      savedAtMs: savedAtMs is int ? savedAtMs : 0,
    );
  }
}

/// Makes sure the server hears that a call is over. A call the server still
/// thinks is running keeps charging the caller, so one lost request must not
/// be the last word: the end is saved on the phone first and sent again until
/// the server has it, also after the app was closed.
class PendingCallEnds {
  PendingCallEnds._()
      : _send = _sendToServer,
        _currentUid = _signedInUid;

  @visibleForTesting
  PendingCallEnds.forTesting({
    required CallEndSender send,
    required String Function() currentUid,
  })  : _send = send,
        _currentUid = currentUid;

  static PendingCallEnds instance = PendingCallEnds._();

  static const String _storageKey = 'pending_call_ends_v1';

  /// The server closes a forgotten call by itself long before this.
  static const Duration _giveUpAfter = Duration(hours: 24);

  /// A request sent just before the internet went away can hang long after it
  /// is back, so it must not hold up the next try. Sending twice is harmless.
  static const Duration _tryFor = Duration(seconds: 6);

  final CallEndSender _send;
  final String Function() _currentUid;

  final Map<String, PendingCallEnd> _ends = <String, PendingCallEnd>{};
  final Map<String, Future<bool>> _sending = <String, Future<bool>>{};
  Future<void>? _loading;
  Future<void> _saving = Future<void>.value();
  Timer? _retryTimer;
  int _retries = 0;
  StreamSubscription<User?>? _authSub;

  @visibleForTesting
  static Duration retryDelay(int retries) =>
      Duration(seconds: retries < 15 ? 2 : 30);

  static String _signedInUid() =>
      FirebaseAuth.instance.currentUser?.uid.trim() ?? '';

  static Future<void> _sendToServer(PendingCallEnd end) => sendCancelOrEnd(
        end,
        cancel: () => FirestoreService.cancelCallOnServer(
          callId: end.callId,
          reason: end.reason,
        ),
        endCall: () => FirestoreService.endCallOnServer(
          callId: end.callId,
          seconds: end.seconds,
          reason: end.reason,
        ),
      );

  /// Only a cancel also tells the other phone to stop ringing. If that person
  /// answered at that very moment, the call is ended instead.
  @visibleForTesting
  static Future<void> sendCancelOrEnd(
    PendingCallEnd end, {
    required Future<void> Function() cancel,
    required Future<void> Function() endCall,
  }) async {
    if (end.reason == FirestorePaths.reasonCallerCancel) {
      try {
        await cancel();
        return;
      } on FirebaseFunctionsException catch (e) {
        if (e.code != 'failed-precondition') rethrow;
      }
    }
    await endCall();
  }

  /// Sends what an earlier run of the app could not. Safe to call again.
  void start() {
    _authSub ??= FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) unawaited(retryNow());
    });
  }

  /// Saves the end of a call before anything is sent.
  Future<void> remember({
    required String callId,
    required int seconds,
    required String reason,
  }) async {
    final safeCallId = callId.trim();
    final uid = _currentUid();
    if (safeCallId.isEmpty || uid.isEmpty) return;
    await _load();
    // The first end is the true one: later tries only repeat it.
    if (_ends.containsKey(safeCallId)) return;
    _ends[safeCallId] = PendingCallEnd(
      uid: uid,
      callId: safeCallId,
      seconds: seconds < 0 ? 0 : seconds,
      reason: reason.trim(),
      savedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _save();
  }

  /// The server already has this call as over.
  Future<void> forget(String callId) async {
    await _load();
    if (_ends.remove(callId.trim()) != null) await _save();
  }

  Future<bool> isPending(String callId) async {
    await _load();
    return _ends.containsKey(callId.trim());
  }

  /// Ends the call on the server. Returns true once the server has it. After
  /// [wait] it returns false and keeps trying in the background.
  Future<bool> end({
    required String callId,
    required int seconds,
    required String reason,
    Duration wait = const Duration(seconds: 12),
  }) async {
    await remember(callId: callId, seconds: seconds, reason: reason);
    final pending = _ends[callId.trim()];
    if (pending == null) return false;
    final done = await _sendOne(pending).timeout(wait, onTimeout: () => false);
    if (!done) {
      _retries = 0;
      _scheduleRetry();
    }
    return done;
  }

  /// Tries every unsent end now, for example when the app is opened again or
  /// the internet is back.
  Future<void> retryNow() async {
    _retries = 0;
    await _retryAll();
  }

  Future<void> _retryAll() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    await _load();
    final uid = _currentUid();
    if (uid.isEmpty) return;

    final oldest = DateTime.now().subtract(_giveUpAfter).millisecondsSinceEpoch;
    final before = _ends.length;
    _ends.removeWhere((_, end) => end.savedAtMs < oldest);
    if (_ends.length != before) await _save();

    final mine = _ends.values.where((end) => end.uid == uid).toList();
    if (mine.isEmpty) return;
    final results = await Future.wait(mine.map(_sendOne));
    if (results.contains(false)) _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_retryTimer?.isActive == true) return;
    _retryTimer = Timer(retryDelay(_retries++), () => unawaited(_retryAll()));
  }

  Future<bool> _sendOne(PendingCallEnd end) =>
      _sending[end.callId] ??= _trySend(end)
          .timeout(_tryFor, onTimeout: () => false)
          .whenComplete(() {
        _sending.remove(end.callId);
      });

  Future<bool> _trySend(PendingCallEnd end) async {
    try {
      await _send(end);
    } on FirebaseFunctionsException catch (e) {
      debugPrint('PendingCallEnds: not sent: ${e.code}');
      const hopeless = {'not-found', 'permission-denied', 'invalid-argument'};
      if (!hopeless.contains(e.code)) return false;
    } catch (e) {
      debugPrint('PendingCallEnds: not sent: ${e.runtimeType}');
      return false;
    }
    await forget(end.callId);
    return true;
  }

  Future<void> _load() => _loading ??= () async {
        try {
          final prefs = await SharedPreferences.getInstance();
          final saved = jsonDecode(prefs.getString(_storageKey) ?? '[]');
          if (saved is! List) return;
          for (final item in saved) {
            final end = PendingCallEnd.fromJson(item);
            if (end != null) _ends.putIfAbsent(end.callId, () => end);
          }
        } catch (e) {
          debugPrint('PendingCallEnds: load failed: ${e.runtimeType}');
        }
      }();

  Future<void> _save() => _saving = _saving.then((_) async {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            _storageKey,
            jsonEncode(_ends.values.map((end) => end.toJson()).toList()),
          );
        } catch (e) {
          debugPrint('PendingCallEnds: save failed: ${e.runtimeType}');
        }
      });
}
