import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/constants/firestore_paths.dart';
import '../core/constants/call_timing.dart';
import 'app_log.dart';
import 'call_latency_tracker.dart';
import 'pending_call_ends.dart';

class CallStartResult {
  const CallStartResult({
    required this.callRef,
    required this.channelId,
    required this.agoraUid,
    required this.agoraToken,
  });

  final DocumentReference<Map<String, dynamic>> callRef;
  final String channelId;
  final int agoraUid;
  final String agoraToken;

  bool get canOpenWaitingScreen => channelId.trim().isNotEmpty;
}

class CallAcceptResult {
  const CallAcceptResult({
    required this.callRef,
    required this.channelId,
    required this.agoraUid,
    required this.agoraToken,
    required this.status,
    required this.alreadyFinal,
  });

  final DocumentReference<Map<String, dynamic>> callRef;
  final String channelId;
  final int agoraUid;
  final String agoraToken;
  final String status;
  final bool alreadyFinal;

  bool get canOpenVoiceScreen => channelId.trim().isNotEmpty;
}

class FirestoreService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static final CollectionReference<Map<String, dynamic>> users =
      _db.collection(FirestorePaths.users);
  static final CollectionReference<Map<String, dynamic>> calls =
      _db.collection(FirestorePaths.calls);
  static final CollectionReference<Map<String, dynamic>> reports =
      _db.collection(FirestorePaths.reports);
  static final CollectionReference<Map<String, dynamic>> reviews =
      _db.collection(FirestorePaths.reviews);

  static final CollectionReference<Map<String, dynamic>> walletTransactions =
      _db.collection(FirestorePaths.walletTransactions);
  static final CollectionReference<Map<String, dynamic>> withdrawalRequests =
      _db.collection(FirestorePaths.withdrawalRequests);
  static final CollectionReference<Map<String, dynamic>> paymentOrders =
      _db.collection(FirestorePaths.paymentOrders);

  static const List<int> rateOptions = <int>[5, 10, 20, 50, 100];

  /// Friendify keeps 40%; the listener keeps 60%. Must match the server.
  static const int platformPercent = 40;

  static const int ringingTimeoutSeconds =
      CallTiming.incomingRingTimeoutSeconds;
  static const int acceptedStaleTimeoutMinutes = 5;

  /// Balance a brand-new account starts with. Test builds pass
  /// --dart-define=FRIENDIFY_STARTING_CREDITS=200 so testers can place calls;
  /// launch builds leave it out and start at 0. The security rules allow
  /// exactly 0 or 200; tighten the rule to 0 when testing credit ends.
  static const int defaultStartingCredits =
      int.fromEnvironment('FRIENDIFY_STARTING_CREDITS') == 200 ? 200 : 0;

  static const int _cleanupPageSize = 20;
  static const Duration _cleanupMyStaleCallsThrottle = Duration(seconds: 12);

  static Future<void>? _cleanupMyStaleCallsInFlight;
  static DateTime? _lastCleanupMyStaleCallsAt;

  static String _newFunctionTraceId(String functionName) {
    return AppLog.makeTraceId('fn.$functionName');
  }

  static Map<String, dynamic> _functionTracePayload(String traceId) {
    return AppLog.cloudFunctionTracePayload(traceId);
  }

  static void _traceFunction(
    String eventName,
    String traceId, {
    Map<String, Object?> fields = const <String, Object?>{},
  }) {
    AppLog.trace(
      eventName,
      area: 'function',
      traceId: traceId,
      fields: fields,
    );
  }

  static String uid() {
    final current = FirebaseAuth.instance.currentUser;
    if (current == null) {
      throw StateError('No authenticated user is available.');
    }
    return current.uid;
  }

  /// Preview and test use only: a stand-in signed-in uid, so screens can be
  /// rendered with sample data without Firebase. Always null in the app.
  static String? debugUidOverride;

  static String? safeUidOrNull() {
    final override = debugUidOverride;
    if (override != null) return override;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;

    final value = user.uid.trim();
    if (value.isEmpty) return null;

    return value;
  }

  static DocumentReference<Map<String, dynamic>> meRef() => users.doc(uid());

  static DocumentReference<Map<String, dynamic>>? safeMeRefOrNull() {
    final safeUid = safeUidOrNull();
    if (safeUid == null) return null;
    return users.doc(safeUid);
  }

  static FirebaseFunctions fn() =>
      FirebaseFunctions.instanceFor(region: 'us-central1');

  static int _asInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.floor();
    return fallback;
  }

  static String _asString(dynamic value, {String fallback = ''}) {
    if (value is String) return value.trim();
    if (value == null) return fallback;
    return value.toString().trim();
  }

  static const Set<String> _safeFunctionFailureReasons = <String>{
    'insufficient_credits',
    'app_check_failed',
    'self_only_chat_mode',
    'peer_only_chat_mode',
    'call_access_not_accepted',
    'caller_not_speaker',
    'listener_mismatch',
    'active_call_exists',
    'peer_busy',
    'caller_busy',
    'wallet_reserve_failed',
    'server_config_missing',
    'unknown_precondition',
    'rate_changed',
  };

  static String functionFailureReason(FirebaseFunctionsException error) {
    final details = error.details;
    if (details is Map) {
      final reason = _asString(details['reason']);
      if (_safeFunctionFailureReasons.contains(reason)) return reason;
    }

    final message = (error.message ?? '').trim();
    if (_safeFunctionFailureReasons.contains(message)) return message;
    if (message == 'App Check token is required.') return 'app_check_failed';
    if (message.startsWith('Insufficient credits')) {
      return 'insufficient_credits';
    }
    if (message == 'You already have an active call') {
      return 'active_call_exists';
    }
    if (message == 'Listener is busy') return 'peer_busy';
    if (message == 'REQUEST_NOT_APPROVED' ||
        message == 'Call is not allowed for this chat yet.' ||
        message == 'CALL_NOT_ALLOWED_FOR_DIRECTION') {
      return 'call_access_not_accepted';
    }
    if (message == 'CALL_APPROVAL_BELONGS_TO_OTHER_DIRECTION') {
      return 'listener_mismatch';
    }
    if (message.startsWith('Agora server configuration is incomplete') ||
        message == 'server_config_missing') {
      return 'server_config_missing';
    }
    return '';
  }

  static int _timestampMs(dynamic value) {
    if (value is Timestamp) {
      return value.toDate().millisecondsSinceEpoch;
    }
    if (value is DateTime) {
      return value.millisecondsSinceEpoch;
    }
    return 0;
  }

  static int _safeNonNegativeSeconds(int value) {
    if (value <= 0) return 0;
    return value;
  }

  static List<String> _sanitizeStringList(List<String> items) {
    final seen = <String>{};
    final out = <String>[];

    for (final item in items) {
      final safe = item.trim();
      if (safe.isEmpty) continue;

      final key = safe.toLowerCase();
      if (seen.contains(key)) continue;

      seen.add(key);
      out.add(safe);
    }

    return out;
  }

  static bool _isFinalCallStatus(String status) {
    return status == FirestorePaths.statusEnded ||
        status == FirestorePaths.statusRejected;
  }

  static bool _isLiveCallStatus(String status) {
    return status == FirestorePaths.statusRinging ||
        status == FirestorePaths.statusAccepted;
  }

  static int _callCreatedAtMs(Map<String, dynamic> data) {
    final createdAtMs = _asInt(data[FirestorePaths.fieldCreatedAtMs]);
    if (createdAtMs > 0) return createdAtMs;
    return _timestampMs(data[FirestorePaths.fieldCreatedAt]);
  }

  static int _callStartedAtMs(Map<String, dynamic> data) {
    return _timestampMs(data[FirestorePaths.fieldStartedAt]);
  }

  static bool _isExpiredRingingCall(Map<String, dynamic> data) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final expiresAtMs = _asInt(data[FirestorePaths.fieldExpiresAtMs]);
    final createdAtMs = _callCreatedAtMs(data);

    if (expiresAtMs > 0 && nowMs > expiresAtMs) return true;

    if (createdAtMs > 0 && nowMs - createdAtMs > ringingTimeoutSeconds * 1000) {
      return true;
    }

    return false;
  }

  static bool _isAcceptedCallMissingStartTooLong(Map<String, dynamic> data) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final startedAtMs = _callStartedAtMs(data);
    if (startedAtMs > 0) {
      return false;
    }

    final createdAtMs = _callCreatedAtMs(data);
    if (createdAtMs <= 0) return false;

    const int maxAgeMs = acceptedStaleTimeoutMinutes * 60 * 1000;
    return nowMs - createdAtMs > maxAgeMs;
  }

  static Future<DocumentSnapshot<Map<String, dynamic>>> _loadCall(
    DocumentReference<Map<String, dynamic>> callRef,
  ) {
    return callRef.get();
  }

  static bool _isParticipantOfCall(
    Map<String, dynamic> call,
    String userId,
  ) {
    final callerId = _asString(call[FirestorePaths.fieldCallerId]);
    final calleeId = _asString(call[FirestorePaths.fieldCalleeId]);
    return callerId == userId || calleeId == userId;
  }

  static Future<void> _runUserWrite({
    required String area,
    required Future<void> Function() write,
  }) async {
    try {
      await write();
    } on FirebaseException catch (e) {
      final reason =
          e.code == 'permission-denied' ? 'permission_denied' : 'failed';
      debugPrint('user_write_failed area=$area reason=$reason');
      rethrow;
    } catch (_) {
      debugPrint('user_write_failed area=$area reason=failed');
      rethrow;
    }
  }

  static Future<void> _touchMe({
    String area = 'profile',
    Map<String, dynamic> extra = const <String, dynamic>{},
  }) async {
    final ref = safeMeRefOrNull();
    if (ref == null) return;

    await _runUserWrite(
      area: area,
      write: () => ref.set({
        ...extra,
        FirestorePaths.fieldLastSeen: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  static int levelFromFollowers(int followers) {
    if (followers >= 100000) return 5;
    if (followers >= 10000) return 4;
    if (followers >= 1000) return 3;
    if (followers >= 100) return 2;
    return 1;
  }

  static int maxVisibleRateForLevel(int level) {
    switch (level) {
      case 5:
        return 100;
      case 4:
        return 50;
      case 3:
        return 20;
      case 2:
        return 10;
      default:
        return 5;
    }
  }

  static List<int> allowedRatesForFollowers(int followers) {
    final level = levelFromFollowers(followers);
    final maxRate = maxVisibleRateForLevel(level);
    return rateOptions.where((rate) => rate <= maxRate).toList();
  }

  static int listenerPayoutFromVisibleRate(int visibleRate) {
    final payout = (visibleRate * (100 - platformPercent)) / 100.0;
    return payout.floor();
  }

  static Future<void> ensureProfile({
    required String email,
    String? displayName,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      throw StateError('Cannot ensure profile without an authenticated user.');
    }

    final safeEmail = email.trim();
    final requestedName = (displayName ?? '').trim();
    final safeName =
        requestedName.isNotEmpty ? requestedName : safeEmail.split('@').first;

    final ref = users.doc(currentUser.uid);
    final snap = await ref.get();

    if (!snap.exists) {
      const int defaultFollowers = 0;
      const int defaultRate = 5;

      await _runUserWrite(
        area: 'profile',
        write: () => ref.set({
          FirestorePaths.fieldUid: currentUser.uid,
          FirestorePaths.fieldEmail: safeEmail,
          FirestorePaths.fieldDisplayName: safeName,
          FirestorePaths.fieldCredits: defaultStartingCredits,
          FirestorePaths.fieldReservedCredits: 0,
          FirestorePaths.fieldEarningsCredits: 0,
          FirestorePaths.fieldPlatformRevenueCredits: 0,
          FirestorePaths.fieldPhotoURL: '',
          FirestorePaths.fieldBio: '',
          FirestorePaths.fieldTopics: <String>[],
          FirestorePaths.fieldLanguages: <String>[],
          FirestorePaths.fieldGender: '',
          FirestorePaths.fieldCity: '',
          FirestorePaths.fieldState: '',
          FirestorePaths.fieldCountry: '',
          FirestorePaths.fieldIsListener: false,
          FirestorePaths.fieldIsAvailable: false,
          FirestorePaths.fieldIsOnCall: false,
          FirestorePaths.fieldCallAvailability: {
            FirestorePaths.fieldOnlyChatMode: false,
            FirestorePaths.fieldUpdatedAt: FieldValue.serverTimestamp(),
            FirestorePaths.fieldUpdatedBy: currentUser.uid,
          },
          FirestorePaths.fieldFollowersCount: defaultFollowers,
          FirestorePaths.fieldLevel: levelFromFollowers(defaultFollowers),
          FirestorePaths.fieldListenerRate: defaultRate,
          FirestorePaths.fieldFollowing: <String>[],
          FirestorePaths.fieldBlocked: <String>[],
          FirestorePaths.fieldFcmTokens: <String>[],
          FirestorePaths.fieldFavoriteListeners: <String>[],
          FirestorePaths.fieldActiveCallId: '',
          FirestorePaths.fieldRatingAvg: 0.0,
          FirestorePaths.fieldRatingCount: 0,
          FirestorePaths.fieldRatingSum: 0,
          FirestorePaths.fieldCreatedAt: FieldValue.serverTimestamp(),
          FirestorePaths.fieldLastSeen: FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)),
      );
      return;
    }

    final data = snap.data() ?? <String, dynamic>{};
    final patch = <String, dynamic>{};

    final existingDisplayName =
        _asString(data[FirestorePaths.fieldDisplayName]);
    if (existingDisplayName.isEmpty && safeName.isNotEmpty) {
      patch[FirestorePaths.fieldDisplayName] = safeName;
    }

    if (data[FirestorePaths.fieldFavoriteListeners] is! List) {
      patch[FirestorePaths.fieldFavoriteListeners] = <String>[];
    }

    if (data[FirestorePaths.fieldTopics] is! List) {
      patch[FirestorePaths.fieldTopics] = <String>[];
    }

    if (data[FirestorePaths.fieldLanguages] is! List) {
      patch[FirestorePaths.fieldLanguages] = <String>[];
    }

    if (data[FirestorePaths.fieldFollowing] is! List) {
      patch[FirestorePaths.fieldFollowing] = <String>[];
    }

    if (data[FirestorePaths.fieldBlocked] is! List) {
      patch[FirestorePaths.fieldBlocked] = <String>[];
    }

    if (data[FirestorePaths.fieldFcmTokens] is! List) {
      patch[FirestorePaths.fieldFcmTokens] = <String>[];
    }

    if (_asString(data[FirestorePaths.fieldGender]).isEmpty) {
      patch[FirestorePaths.fieldGender] = '';
    }
    if (_asString(data[FirestorePaths.fieldCity]).isEmpty) {
      patch[FirestorePaths.fieldCity] = '';
    }
    if (_asString(data[FirestorePaths.fieldState]).isEmpty) {
      patch[FirestorePaths.fieldState] = '';
    }
    if (_asString(data[FirestorePaths.fieldCountry]).isEmpty) {
      patch[FirestorePaths.fieldCountry] = '';
    }

    if (patch.isEmpty) return;

    patch[FirestorePaths.fieldLastSeen] = FieldValue.serverTimestamp();
    await _runUserWrite(
      area: 'profile',
      write: () => ref.set(patch, SetOptions(merge: true)),
    );
  }

  static Future<void> addFcmTokenForUser({
    required String uid,
    required String token,
  }) async {
    final safeUid = uid.trim();
    final safeToken = token.trim();

    if (safeUid.isEmpty || safeToken.isEmpty) return;

    final ref = users.doc(safeUid);
    final snap = await ref.get();
    if (!snap.exists) return;

    // Keep only the newest N tokens. A blind arrayUnion can grow the list past
    // the Firestore-rules cap (max 20), after which every new-device
    // registration would be silently rejected. Cap well under that limit.
    const maxTokens = 10;
    final raw = snap.data()?[FirestorePaths.fieldFcmTokens];
    final tokens = raw is List
        ? raw
            .whereType<String>()
            .map((t) => t.trim())
            .where((t) => t.isNotEmpty)
            .toList()
        : <String>[];
    tokens.removeWhere((t) => t == safeToken);
    tokens.add(safeToken);
    final capped = tokens.length > maxTokens
        ? tokens.sublist(tokens.length - maxTokens)
        : tokens;

    await _runUserWrite(
      area: 'fcm',
      write: () => ref.update({
        FirestorePaths.fieldFcmTokens: capped,
        FirestorePaths.fieldLastSeen: FieldValue.serverTimestamp(),
      }),
    );
  }

  static Future<void> addMyFcmToken(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final safeEmail = user.email?.trim() ?? '';
    final safeDisplayName = user.displayName?.trim();

    await ensureProfile(
      email: safeEmail,
      displayName: safeDisplayName?.isEmpty == true ? null : safeDisplayName,
    );

    await addFcmTokenForUser(uid: user.uid, token: token);
  }

  static Future<void> removeFcmTokenForUser({
    required String uid,
    required String token,
  }) async {
    final safeUid = uid.trim();
    final safeToken = token.trim();

    if (safeUid.isEmpty || safeToken.isEmpty) return;

    final ref = users.doc(safeUid);
    final snap = await ref.get();
    if (!snap.exists) return;

    await _runUserWrite(
      area: 'fcm',
      write: () => ref.update({
        FirestorePaths.fieldFcmTokens: FieldValue.arrayRemove([safeToken]),
        FirestorePaths.fieldLastSeen: FieldValue.serverTimestamp(),
      }),
    );
  }

  static Future<void> removeMyFcmToken(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await removeFcmTokenForUser(uid: user.uid, token: token);
  }

  static Future<void> setDisplayName(String value) async {
    final safeValue = value.trim();
    if (safeValue.isEmpty) return;

    await _touchMe(extra: {
      FirestorePaths.fieldDisplayName: safeValue,
    });
  }

  static Future<void> setPhotoUrl(String value) async {
    await _touchMe(extra: {
      FirestorePaths.fieldPhotoURL: value.trim(),
    });
  }

  static Future<void> setListenerMode(bool enabled) async {
    final ref = safeMeRefOrNull();
    if (ref == null) return;

    await _runUserWrite(
      area: 'profile',
      write: () => ref.set({
        FirestorePaths.fieldIsListener: enabled,
        FirestorePaths.fieldIsAvailable: enabled,
        FirestorePaths.fieldLastSeen: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  static Future<void> setAvailability(bool available) async {
    final ref = safeMeRefOrNull();
    if (ref == null) return;

    await _runUserWrite(
      area: 'presence',
      write: () => ref.set({
        FirestorePaths.fieldIsAvailable: available,
        FirestorePaths.fieldLastSeen: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  /// Marks me as recently active. An update (not a merge-set), so it can never
  /// create a half-made profile before sign-up finishes.
  static Future<void> touchLastSeen() async {
    final ref = safeMeRefOrNull();
    if (ref == null) return;
    await ref.update({
      FirestorePaths.fieldLastSeen: FieldValue.serverTimestamp(),
    });
  }

  static Future<void> setOnlyChatMode(bool enabled) async {
    final ref = safeMeRefOrNull();
    final uid = safeUidOrNull();
    if (ref == null || uid == null) return;
    final now = Timestamp.now();

    await _runUserWrite(
      area: 'callAvailability',
      write: () => ref.update({
        FirestorePaths.fieldCallAvailability: {
          FirestorePaths.fieldOnlyChatMode: enabled,
          FirestorePaths.fieldUpdatedAt: now,
          FirestorePaths.fieldUpdatedBy: uid,
        },
      }),
    );
  }

  static Future<void> setListenerRate(int visibleRate) async {
    final ref = safeMeRefOrNull();
    if (ref == null) return;

    final snap = await ref.get();
    final data = snap.data() ?? <String, dynamic>{};

    final followers = _asInt(data[FirestorePaths.fieldFollowersCount]);
    final allowedRates = allowedRatesForFollowers(followers);

    if (!allowedRates.contains(visibleRate)) {
      throw StateError('Selected rate is not allowed for current level.');
    }

    await _runUserWrite(
      area: 'profile',
      write: () => ref.set({
        FirestorePaths.fieldListenerRate: visibleRate,
        FirestorePaths.fieldLastSeen: FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  static Future<void> followUser(String userId) async {
    final myUid = safeUidOrNull();
    if (myUid == null) return;

    final safeUserId = userId.trim();
    if (safeUserId.isEmpty || safeUserId == myUid) return;

    await _touchMe(extra: {
      FirestorePaths.fieldFollowing: FieldValue.arrayUnion([safeUserId]),
    });
  }

  static Future<void> unfollowUser(String userId) async {
    final myUid = safeUidOrNull();
    if (myUid == null) return;

    final safeUserId = userId.trim();
    if (safeUserId.isEmpty || safeUserId == myUid) return;

    await _touchMe(extra: {
      FirestorePaths.fieldFollowing: FieldValue.arrayRemove([safeUserId]),
    });
  }

  static Future<void> addFavoriteListener(String listenerId) async {
    final myUid = safeUidOrNull();
    if (myUid == null) return;

    final safeListenerId = listenerId.trim();
    if (safeListenerId.isEmpty || safeListenerId == myUid) return;

    await _touchMe(extra: {
      FirestorePaths.fieldFavoriteListeners: FieldValue.arrayUnion([
        safeListenerId,
      ]),
    });
  }

  static Future<void> removeFavoriteListener(String listenerId) async {
    final myUid = safeUidOrNull();
    if (myUid == null) return;

    final safeListenerId = listenerId.trim();
    if (safeListenerId.isEmpty || safeListenerId == myUid) return;

    await _touchMe(extra: {
      FirestorePaths.fieldFavoriteListeners: FieldValue.arrayRemove([
        safeListenerId,
      ]),
    });
  }

  static Future<void> updateProfile({
    required String displayName,
    required String bio,
    required List<String> topics,
    required List<String> languages,
    String? gender,
    String? city,
    String? state,
    String? country,
  }) async {
    final safeName = displayName.trim();
    final safeBio = bio.trim();

    await _touchMe(extra: {
      FirestorePaths.fieldDisplayName: safeName,
      FirestorePaths.fieldBio: safeBio,
      FirestorePaths.fieldTopics: _sanitizeStringList(topics),
      FirestorePaths.fieldLanguages: _sanitizeStringList(languages),
      FirestorePaths.fieldGender: (gender ?? '').trim(),
      FirestorePaths.fieldCity: (city ?? '').trim(),
      FirestorePaths.fieldState: (state ?? '').trim(),
      FirestorePaths.fieldCountry: (country ?? '').trim(),
    });
  }

  /// Create profile step: name, birth date, zodiac, gender, "I am a",
  /// country and city.
  static Future<void> updateProfileBasics({
    required String displayName,
    required String birthDate,
    required String zodiac,
    required String gender,
    required String occupation,
    required String country,
    String state = '',
    required String city,
  }) {
    return _touchMe(extra: {
      FirestorePaths.fieldDisplayName: displayName.trim(),
      FirestorePaths.fieldBirthDate: birthDate.trim(),
      FirestorePaths.fieldZodiac: zodiac.trim(),
      FirestorePaths.fieldGender: gender.trim(),
      FirestorePaths.fieldOccupation: occupation.trim(),
      FirestorePaths.fieldCountry: country.trim(),
      FirestorePaths.fieldState: state.trim(),
      FirestorePaths.fieldCity: city.trim(),
    });
  }

  static Future<void> clearMyActiveCallFlagIfOrphaned() async {
    debugPrint(
      'clearMyActiveCallFlagIfOrphaned skipped: activeCallId authority is server-owned.',
    );
  }

  static Future<CallStartResult?> createCallToListener({
    required String listenerId,
    int? expectedRate,
  }) async {
    final myUid = safeUidOrNull();
    if (myUid == null) return null;

    final safeListenerId = listenerId.trim();
    if (safeListenerId.isEmpty || safeListenerId == myUid) return null;
    final pendingTraceKey = CallLatencyTracker.outgoingPendingKey(
      safeListenerId,
    );
    var pendingRegistered = false;
    final traceId = _newFunctionTraceId('startCall_v2');

    try {
      pendingRegistered = CallLatencyTracker.registerPending(pendingTraceKey);
      if (!pendingRegistered) {
        return null;
      }
      // A last call the server has not heard the end of would block this one.
      await PendingCallEnds.instance
          .retryNow()
          .timeout(const Duration(seconds: 8), onTimeout: () {});
      await cleanupMyStaleCalls();
      CallLatencyTracker.trace(
        'call.tap_call_now',
        callId: pendingTraceKey,
        actorRole: 'caller',
        extra: <String, Object?>{'listenerId': safeListenerId},
      );
      CallLatencyTracker.trace(
        'call.start_callable_begin',
        callId: pendingTraceKey,
        actorRole: 'caller',
        extra: <String, Object?>{'traceId': traceId},
      );
      _traceFunction(
        'function.startCall_v2.begin',
        traceId,
        fields: <String, Object?>{'listenerId': safeListenerId},
      );

      final result = await fn().httpsCallable('startCall_v2').call(
        <String, dynamic>{
          'listenerId': safeListenerId,
          // The server refuses the call if the rate is now higher.
          if (expectedRate != null && expectedRate > 0)
            'expectedRate': expectedRate,
          ..._functionTracePayload(traceId),
        },
      );

      final data = result.data;
      if (data is! Map) {
        debugPrint('startCall_v2 invalid response type=${data.runtimeType}');
        throw StateError('startCall_v2 returned invalid response.');
      }

      final rawCallId = data[FirestorePaths.fieldCallId];
      final callId = rawCallId is String ? rawCallId.trim() : '';
      if (callId.isEmpty) {
        debugPrint('startCall_v2 returned empty callId');
        throw StateError('startCall_v2 returned empty callId.');
      }
      CallLatencyTracker.attachPending(
        pendingKey: pendingTraceKey,
        callId: callId,
      );

      final channelId = data[FirestorePaths.fieldChannelId] is String
          ? (data[FirestorePaths.fieldChannelId] as String).trim()
          : '';
      final callerAgoraUid = _asInt(data['callerAgoraUid']);
      final agoraUid = _asInt(
        data[FirestorePaths.fieldAgoraUid],
        fallback: callerAgoraUid,
      );
      final agoraToken = data[FirestorePaths.fieldAgoraToken] is String
          ? (data[FirestorePaths.fieldAgoraToken] as String).trim()
          : '';
      CallLatencyTracker.trace(
        'call.uid_resolved',
        callId: callId,
        actorRole: 'caller',
        extra: <String, Object?>{
          'uidPresent': agoraUid > 0,
          'agoraUidPresent': _asInt(data[FirestorePaths.fieldAgoraUid]) > 0,
          'callerAgoraUidPresent': callerAgoraUid > 0,
        },
      );
      CallLatencyTracker.trace(
        'call.start_callable_success',
        callId: callId,
        actorRole: 'caller',
        extra: <String, Object?>{
          'traceId': traceId,
          'channelReady': channelId.isNotEmpty,
          'tokenPresent': agoraToken.isNotEmpty,
        },
      );
      _traceFunction(
        'function.startCall_v2.success',
        traceId,
        fields: <String, Object?>{
          'callId': callId,
          'channelReady': channelId.isNotEmpty,
          'tokenPresent': agoraToken.isNotEmpty,
        },
      );

      return CallStartResult(
        callRef: calls.doc(callId),
        channelId: channelId,
        agoraUid: agoraUid,
        agoraToken: agoraToken,
      );
    } on FirebaseFunctionsException catch (e) {
      final failureReason = functionFailureReason(e);
      CallLatencyTracker.trace(
        'call.start_callable_failed',
        callId: pendingTraceKey,
        actorRole: 'caller',
        extra: <String, Object?>{
          'traceId': traceId,
          'code': e.code,
          if (failureReason.isNotEmpty) 'failureReason': failureReason,
        },
      );
      _traceFunction(
        'function.startCall_v2.failed',
        traceId,
        fields: <String, Object?>{
          'callId': pendingTraceKey,
          'code': e.code,
          if (failureReason.isNotEmpty) 'failureReason': failureReason,
        },
      );
      debugPrint(
        'startCall_v2 failed: '
        'code=${e.code} '
        'failureReason=${failureReason.isEmpty ? 'unknown' : failureReason} '
        'messagePresent=${(e.message ?? '').trim().isNotEmpty}',
      );
      rethrow;
    } catch (e) {
      final debugDetails = _compactErrorDebugDetails(e);
      CallLatencyTracker.trace(
        'call.start_callable_failed',
        callId: pendingTraceKey,
        actorRole: 'caller',
        extra: <String, Object?>{
          'traceId': traceId,
          ...debugDetails,
        },
      );
      _traceFunction(
        'function.startCall_v2.failed',
        traceId,
        fields: <String, Object?>{
          'callId': pendingTraceKey,
          ...debugDetails,
        },
      );
      debugPrint('startCall_v2 failed: ${_formatErrorDebugDetails(e)}');
      rethrow;
    } finally {
      if (pendingRegistered) {
        CallLatencyTracker.clearPending(pendingTraceKey);
      }
    }
  }

  static Future<void> rejectCall(
    DocumentReference<Map<String, dynamic>> callRef, {
    String? rejectedReason,
  }) async {
    final myUid = FirebaseAuth.instance.currentUser?.uid.trim() ?? '';
    if (myUid.isEmpty) return;

    final snap = await _loadCall(callRef);
    if (!snap.exists) return;

    final data = snap.data() ?? <String, dynamic>{};
    final status = _asString(data[FirestorePaths.fieldStatus]);

    if (_isFinalCallStatus(status)) return;
    if (status != FirestorePaths.statusRinging) return;
    if (!_isParticipantOfCall(data, myUid)) return;

    final safeReason = (rejectedReason ?? '').trim();

    final traceId = _newFunctionTraceId('rejectIncomingCall_v1');
    _traceFunction(
      'function.rejectIncomingCall_v1.begin',
      traceId,
      fields: <String, Object?>{'callId': callRef.id, 'reason': safeReason},
    );
    await fn().httpsCallable('rejectIncomingCall_v1').call({
      'callId': callRef.id,
      'rejectedReason': safeReason,
      ..._functionTracePayload(traceId),
    });
    _traceFunction(
      'function.rejectIncomingCall_v1.success',
      traceId,
      fields: <String, Object?>{'callId': callRef.id},
    );
  }

  static Future<void> rejectCallById(
    String callId, {
    String? rejectedReason,
  }) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty || safeUidOrNull() == null) return;

    final safeReason = (rejectedReason ?? '').trim();
    final traceId = _newFunctionTraceId('rejectIncomingCall_v1');
    _traceFunction(
      'function.rejectIncomingCall_v1.begin',
      traceId,
      fields: <String, Object?>{'callId': safeCallId, 'reason': safeReason},
    );
    await fn().httpsCallable('rejectIncomingCall_v1').call({
      'callId': safeCallId,
      'rejectedReason': safeReason,
      ..._functionTracePayload(traceId),
    });
    _traceFunction(
      'function.rejectIncomingCall_v1.success',
      traceId,
      fields: <String, Object?>{'callId': safeCallId},
    );
  }

  static Future<void> cancelOutgoingCall({
    required DocumentReference<Map<String, dynamic>> callRef,
    required String reason,
  }) async {
    final safeUid = safeUidOrNull();
    if (safeUid == null) return;

    final snap = await _loadCall(callRef);
    if (!snap.exists) return;

    final call = snap.data() ?? <String, dynamic>{};
    final status = _asString(call[FirestorePaths.fieldStatus]);
    final callerId = _asString(call[FirestorePaths.fieldCallerId]);

    if (_isFinalCallStatus(status)) return;
    if (status != FirestorePaths.statusRinging) return;
    if (callerId != safeUid) return;

    await cancelCallOnServer(callId: callRef.id, reason: reason.trim());
  }

  /// Stops a call that still rings, on both phones. The server refuses it
  /// with 'failed-precondition' when the call was already answered.
  static Future<void> cancelCallOnServer({
    required String callId,
    required String reason,
  }) async {
    final traceId = _newFunctionTraceId('cancelOutgoingCall_v1');
    _traceFunction(
      'function.cancelOutgoingCall_v1.begin',
      traceId,
      fields: <String, Object?>{'callId': callId, 'reason': reason},
    );
    await fn()
        .httpsCallable(
      'cancelOutgoingCall_v1',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
    )
        .call({
      'callId': callId,
      'reason': reason,
      ..._functionTracePayload(traceId),
    });
    _traceFunction(
      'function.cancelOutgoingCall_v1.success',
      traceId,
      fields: <String, Object?>{'callId': callId},
    );
  }

  static Future<CallAcceptResult?> acceptCall(
    DocumentReference<Map<String, dynamic>> callRef,
  ) async {
    final myUid = safeUidOrNull();
    if (myUid == null) return null;

    final snap = await _loadCall(callRef);
    if (!snap.exists) return null;

    final call = snap.data() ?? <String, dynamic>{};
    final calleeId = _asString(call[FirestorePaths.fieldCalleeId]);
    final status = _asString(call[FirestorePaths.fieldStatus]);

    if (_isFinalCallStatus(status)) return null;
    if (calleeId != myUid) return null;
    if (status != FirestorePaths.statusRinging) return null;

    if (_isExpiredRingingCall(call)) {
      await rejectCall(
        callRef,
        rejectedReason: FirestorePaths.reasonTimeout,
      );
      return null;
    }

    CallLatencyTracker.trace(
      'call.accept_callable_begin',
      callId: callRef.id,
      actorRole: 'callee',
    );
    final traceId = _newFunctionTraceId('acceptIncomingCall_v1');
    _traceFunction(
      'function.acceptIncomingCall_v1.begin',
      traceId,
      fields: <String, Object?>{'callId': callRef.id},
    );
    final result = await fn().httpsCallable('acceptIncomingCall_v1').call({
      'callId': callRef.id,
      ..._functionTracePayload(traceId),
    });
    _traceFunction(
      'function.acceptIncomingCall_v1.success',
      traceId,
      fields: <String, Object?>{'callId': callRef.id},
    );
    return _acceptResultFromCallableData(callRef, result.data);
  }

  static Future<CallAcceptResult?> acceptCallById(String callId) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty || safeUidOrNull() == null) return null;

    final callRef = calls.doc(safeCallId);
    CallLatencyTracker.trace(
      'call.accept_callable_begin',
      callId: callRef.id,
      actorRole: 'callee',
    );
    final traceId = _newFunctionTraceId('acceptIncomingCall_v1');
    _traceFunction(
      'function.acceptIncomingCall_v1.begin',
      traceId,
      fields: <String, Object?>{'callId': callRef.id},
    );
    final result = await fn().httpsCallable('acceptIncomingCall_v1').call({
      'callId': callRef.id,
      ..._functionTracePayload(traceId),
    });
    _traceFunction(
      'function.acceptIncomingCall_v1.success',
      traceId,
      fields: <String, Object?>{'callId': callRef.id},
    );
    return _acceptResultFromCallableData(callRef, result.data);
  }

  static CallAcceptResult? _acceptResultFromCallableData(
    DocumentReference<Map<String, dynamic>> callRef,
    Object? data,
  ) {
    if (data is! Map) return null;

    final channelId = data[FirestorePaths.fieldChannelId] is String
        ? (data[FirestorePaths.fieldChannelId] as String).trim()
        : '';
    final calleeAgoraUid = _asInt(data['calleeAgoraUid']);
    final agoraUid = _asInt(
      data[FirestorePaths.fieldAgoraUid],
      fallback: calleeAgoraUid,
    );
    final agoraToken = data[FirestorePaths.fieldAgoraToken] is String
        ? (data[FirestorePaths.fieldAgoraToken] as String).trim()
        : '';
    final responseStatus = data[FirestorePaths.fieldStatus] is String
        ? (data[FirestorePaths.fieldStatus] as String).trim()
        : '';
    final alreadyFinal = data['alreadyFinal'] == true;
    CallLatencyTracker.trace(
      'call.uid_resolved',
      callId: callRef.id,
      actorRole: 'callee',
      extra: <String, Object?>{
        'uidPresent': agoraUid > 0,
        'agoraUidPresent': _asInt(data[FirestorePaths.fieldAgoraUid]) > 0,
        'calleeAgoraUidPresent': calleeAgoraUid > 0,
      },
    );
    CallLatencyTracker.trace(
      'call.accept_callable_success',
      callId: callRef.id,
      actorRole: 'callee',
      extra: <String, Object?>{
        'status': responseStatus,
        'tokenPresent': agoraToken.isNotEmpty,
      },
    );

    return CallAcceptResult(
      callRef: callRef,
      channelId: channelId,
      agoraUid: agoraUid,
      agoraToken: agoraToken,
      status: responseStatus,
      alreadyFinal: alreadyFinal,
    );
  }

  static Future<void> markCallJoined({
    required String callId,
  }) async {
    final safeCallId = callId.trim();
    if (safeCallId.isEmpty || safeUidOrNull() == null) return;

    final traceId = _newFunctionTraceId('markCallJoined_v1');
    _traceFunction(
      'function.markCallJoined_v1.begin',
      traceId,
      fields: <String, Object?>{'callId': safeCallId},
    );
    await fn().httpsCallable('markCallJoined_v1').call({
      'callId': safeCallId,
      ..._functionTracePayload(traceId),
    });
    _traceFunction(
      'function.markCallJoined_v1.success',
      traceId,
      fields: <String, Object?>{'callId': safeCallId},
    );
  }

  /// Tells the server this call is over. Safe to send more than once.
  static Future<void> endCallOnServer({
    required String callId,
    required int seconds,
    required String reason,
  }) async {
    final traceId = _newFunctionTraceId('endCallAuthoritative_v1');
    _traceFunction(
      'function.endCallAuthoritative_v1.begin',
      traceId,
      fields: <String, Object?>{
        'callId': callId,
        'reason': reason,
        'endedSeconds': _safeNonNegativeSeconds(seconds),
      },
    );
    await fn()
        .httpsCallable(
      'endCallAuthoritative_v1',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
    )
        .call({
      'callId': callId,
      'reason': reason,
      'endedSeconds': _safeNonNegativeSeconds(seconds),
      ..._functionTracePayload(traceId),
    });
    _traceFunction(
      'function.endCallAuthoritative_v1.success',
      traceId,
      fields: <String, Object?>{'callId': callId},
    );
  }

  static Future<void> endCallWithBilling({
    required DocumentReference<Map<String, dynamic>> callRef,
    required int seconds,
    String? reason,
  }) async {
    final safeUid = safeUidOrNull();
    if (safeUid == null) return;

    final snap = await _loadCall(callRef);
    if (!snap.exists) return;

    final call = snap.data() ?? <String, dynamic>{};
    final status = _asString(call[FirestorePaths.fieldStatus]);

    if (_isFinalCallStatus(status)) return;
    if (status != FirestorePaths.statusAccepted) return;
    if (!_isParticipantOfCall(call, safeUid)) return;

    final safeReason = (reason ?? '').trim();

    await endCallOnServer(
      callId: callRef.id,
      seconds: seconds,
      reason: safeReason,
    );
  }

  static Future<void> endCallNoCharge({
    required DocumentReference<Map<String, dynamic>> callRef,
    required String reason,
    int seconds = 0,
  }) async {
    final snap = await _loadCall(callRef);
    if (!snap.exists) return;

    final call = snap.data() ?? <String, dynamic>{};
    final status = _asString(call[FirestorePaths.fieldStatus]);

    if (_isFinalCallStatus(status)) return;

    final currentUid = FirebaseAuth.instance.currentUser?.uid.trim() ?? '';
    if (currentUid.isEmpty) return;
    if (!_isParticipantOfCall(call, currentUid)) {
      return;
    }

    if (status != FirestorePaths.statusAccepted &&
        status != FirestorePaths.statusRinging) {
      return;
    }

    final safeReason = reason.trim();

    if (status == FirestorePaths.statusRinging) {
      final callerId = _asString(call[FirestorePaths.fieldCallerId]);
      if (callerId == currentUid) {
        final traceId = _newFunctionTraceId('cancelOutgoingCall_v1');
        _traceFunction(
          'function.cancelOutgoingCall_v1.begin',
          traceId,
          fields: <String, Object?>{
            'callId': callRef.id,
            'reason': safeReason,
          },
        );
        await fn().httpsCallable('cancelOutgoingCall_v1').call({
          'callId': callRef.id,
          'reason': safeReason,
          ..._functionTracePayload(traceId),
        });
        _traceFunction(
          'function.cancelOutgoingCall_v1.success',
          traceId,
          fields: <String, Object?>{'callId': callRef.id},
        );
      } else {
        final traceId = _newFunctionTraceId('rejectIncomingCall_v1');
        _traceFunction(
          'function.rejectIncomingCall_v1.begin',
          traceId,
          fields: <String, Object?>{
            'callId': callRef.id,
            'reason': safeReason,
          },
        );
        await fn().httpsCallable('rejectIncomingCall_v1').call({
          'callId': callRef.id,
          'rejectedReason': safeReason,
          ..._functionTracePayload(traceId),
        });
        _traceFunction(
          'function.rejectIncomingCall_v1.success',
          traceId,
          fields: <String, Object?>{'callId': callRef.id},
        );
      }
      return;
    }

    await endCallOnServer(
      callId: callRef.id,
      seconds: seconds,
      reason: safeReason,
    );
  }

  static Future<void> claimMyListenerPayouts() async {
    debugPrint(
      'claimMyListenerPayouts skipped: payout authority is server-owned.',
    );
  }

  static Future<bool> submitReviewCreateOnly({
    required String callId,
    required String reviewedUserId,
    required int stars,
    required String text,
  }) async {
    final reviewerId = safeUidOrNull();
    if (reviewerId == null) return false;

    final safeCallId = callId.trim();
    final safeReviewedUserId = reviewedUserId.trim();
    final safeStars = stars.clamp(1, 5);
    final safeText = text.trim();

    if (safeCallId.isEmpty) return false;
    if (safeReviewedUserId.isEmpty) return false;
    if (safeReviewedUserId == reviewerId) return false;

    final callSnap = await calls.doc(safeCallId).get();
    if (!callSnap.exists) return false;

    final call = callSnap.data() ?? <String, dynamic>{};
    final status = _asString(call[FirestorePaths.fieldStatus]);
    if (status != FirestorePaths.statusEnded) return false;
    if (!_isParticipantOfCall(call, reviewerId)) return false;

    final callerId = _asString(call[FirestorePaths.fieldCallerId]);
    final calleeId = _asString(call[FirestorePaths.fieldCalleeId]);
    final expectedReviewedUserId = callerId == reviewerId ? calleeId : callerId;

    if (expectedReviewedUserId.isEmpty) return false;
    if (expectedReviewedUserId != safeReviewedUserId) return false;

    final docId = '${safeCallId}_$reviewerId';
    final ref = reviews.doc(docId);

    return _db.runTransaction<bool>((tx) async {
      final existing = await tx.get(ref);
      if (existing.exists) return false;

      tx.set(ref, {
        FirestorePaths.fieldCallId: safeCallId,
        FirestorePaths.fieldReviewerId: reviewerId,
        FirestorePaths.fieldReviewedUserId: safeReviewedUserId,
        FirestorePaths.fieldStars: safeStars,
        FirestorePaths.fieldComment: safeText,
        FirestorePaths.fieldCreatedAt: FieldValue.serverTimestamp(),
      });

      return true;
    });
  }

  static Future<void> _cleanupLiveCallsForRole({
    required String field,
    required String myUid,
  }) async {
    Query<Map<String, dynamic>> query = calls
        .where(field, isEqualTo: myUid)
        .orderBy(FirestorePaths.fieldCreatedAtMs, descending: true)
        .limit(_cleanupPageSize);

    final snap = await query.get();
    if (snap.docs.isEmpty) return;

    for (final doc in snap.docs) {
      final data = doc.data();
      final status = _asString(data[FirestorePaths.fieldStatus]);

      if (!_isLiveCallStatus(status)) continue;

      final callerId = _asString(data[FirestorePaths.fieldCallerId]);
      final calleeId = _asString(data[FirestorePaths.fieldCalleeId]);

      if (status == FirestorePaths.statusRinging) {
        if (!_isExpiredRingingCall(data)) continue;

        try {
          if (calleeId == myUid) {
            await rejectCall(
              doc.reference,
              rejectedReason: FirestorePaths.reasonTimeout,
            );
          } else if (callerId == myUid) {
            await cancelOutgoingCall(
              callRef: doc.reference,
              reason: FirestorePaths.reasonCallerTimeoutCleanup,
            );
          }
        } catch (_) {
          // ignore cleanup failure
        }
        continue;
      }

      if (status == FirestorePaths.statusAccepted &&
          _isAcceptedCallMissingStartTooLong(data)) {
        try {
          await endCallNoCharge(
            callRef: doc.reference,
            reason: FirestorePaths.reasonStaleTimeout,
          );
        } catch (_) {
          // ignore cleanup failure
        }
      }
    }
  }

  static bool _cleanupThrottleWindowActive() {
    final lastAt = _lastCleanupMyStaleCallsAt;
    if (lastAt == null) return false;
    return DateTime.now().difference(lastAt) < _cleanupMyStaleCallsThrottle;
  }

  static Future<void> cleanupMyStaleCalls() async {
    final myUid = safeUidOrNull();
    if (myUid == null) return;

    final inFlight = _cleanupMyStaleCallsInFlight;
    if (inFlight != null) {
      return inFlight;
    }

    if (_cleanupThrottleWindowActive()) {
      return;
    }

    final future = () async {
      try {
        try {
          await _cleanupLiveCallsForRole(
            field: FirestorePaths.fieldCallerId,
            myUid: myUid,
          );
        } catch (_) {
          // ignore caller cleanup failure
        }

        try {
          await _cleanupLiveCallsForRole(
            field: FirestorePaths.fieldCalleeId,
            myUid: myUid,
          );
        } catch (_) {
          // ignore callee cleanup failure
        }

        _lastCleanupMyStaleCallsAt = DateTime.now();
      } finally {
        _cleanupMyStaleCallsInFlight = null;
      }
    }();

    _cleanupMyStaleCallsInFlight = future;
    return future;
  }

  /// Sends a report to the Friendify team. [callId] may be empty when the
  /// report comes from a chat or a profile; then [context] says which.
  static Future<void> report({
    required String reportedUserId,
    required String callId,
    required String reason,
    String context = '',
  }) async {
    final safeReporterId = safeUidOrNull();
    if (safeReporterId == null) return;

    final safeReportedUserId = reportedUserId.trim();
    final safeCallId = callId.trim();
    final safeReason = reason.trim();

    final safeContext = context.trim();
    if (safeReportedUserId.isEmpty || safeReason.isEmpty) return;
    if (safeCallId.isEmpty && safeContext.isEmpty) return;

    if (safeReportedUserId == safeReporterId) return;

    await reports.add({
      FirestorePaths.fieldReporterId: safeReporterId,
      'reportedUserId': safeReportedUserId,
      FirestorePaths.fieldCallId: safeCallId,
      if (safeCallId.isEmpty) 'context': safeContext,
      FirestorePaths.fieldReason: safeReason,
      FirestorePaths.fieldCreatedAt: FieldValue.serverTimestamp(),
    });
  }

  static Future<void> blockUser(String userId) async {
    final safeUid = safeUidOrNull();
    if (safeUid == null) return;

    final safeUserId = userId.trim();
    if (safeUserId.isEmpty || safeUserId == safeUid) return;

    await _touchMe(extra: {
      FirestorePaths.fieldBlocked: FieldValue.arrayUnion([safeUserId]),
    });
  }

  static Future<void> unblockUser(String userId) async {
    final safeUid = safeUidOrNull();
    if (safeUid == null) return;

    final safeUserId = userId.trim();
    if (safeUserId.isEmpty || safeUserId == safeUid) return;

    await _touchMe(extra: {
      FirestorePaths.fieldBlocked: FieldValue.arrayRemove([safeUserId]),
    });
  }

  static Future<void> addWalletTransaction({
    required String userId,
    required String type,
    required int amount,
    required int balanceAfter,
    required String direction,
    String method = 'system',
    String notes = '',
    String status = 'completed',
    String source = FirestorePaths.txSourceSystem,
    String currency = 'INR',
    String callId = '',
    String paymentOrderId = '',
    String paymentId = '',
    String withdrawalRequestId = '',
    String idempotencyKey = '',
    String gateway = '',
    Map<String, dynamic>? metadata,
  }) async {
    debugPrint(
      'addWalletTransaction skipped: wallet ledger authority is server-owned.',
    );
  }

  static Future<DocumentReference<Map<String, dynamic>>>
      createWithdrawalRequest({
    required int amount,
    String note = '',
    String payoutMode = 'manual_test',
    bool realMoneyEnabled = false,
    Map<String, dynamic>? payoutAccountSnapshot,
  }) async {
    final safeUid = safeUidOrNull();
    if (safeUid == null) {
      throw StateError('Cannot request withdrawal without login.');
    }

    final result = await fn().httpsCallable('requestWithdrawal_v1').call({
      'amount': amount,
      'note': note.trim(),
      'payoutMode': payoutMode.trim(),
      'realMoneyEnabled': realMoneyEnabled,
      'payoutAccountSnapshot': payoutAccountSnapshot ?? <String, dynamic>{},
    });

    final data = result.data;
    if (data is! Map) {
      throw StateError('requestWithdrawal_v1 returned invalid response.');
    }

    final requestId = _asString(data['requestId']);
    if (requestId.isEmpty) {
      throw StateError('requestWithdrawal_v1 returned empty requestId.');
    }

    return withdrawalRequests.doc(requestId);
  }

  static Future<void> cancelWithdrawalRequest({
    required DocumentReference<Map<String, dynamic>> requestRef,
  }) async {
    final safeUid = safeUidOrNull();
    if (safeUid == null) return;

    final requestId = requestRef.id.trim();
    if (requestId.isEmpty) return;

    await fn().httpsCallable('cancelMyWithdrawal_v1').call({
      'requestId': requestId,
    });
  }

  static Map<String, Object?> _compactErrorDebugDetails(Object error) {
    if (error is PlatformException) {
      return <String, Object?>{
        'errorType': 'PlatformException',
        'platformCode': error.code,
        'messagePresent': (error.message ?? '').trim().isNotEmpty,
        'detailsPresent': error.details != null,
      };
    }

    if (error is FirebaseException) {
      return <String, Object?>{
        'errorType': error.runtimeType.toString(),
        'firebaseCode': error.code,
        'messagePresent': (error.message ?? '').trim().isNotEmpty,
      };
    }

    return <String, Object?>{'errorType': error.runtimeType.toString()};
  }

  static String _formatErrorDebugDetails(Object error) {
    final details = _compactErrorDebugDetails(error);
    return details.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join(' ');
  }
}
