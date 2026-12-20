import 'dart:async';
// Sample data for screen previews. Swaps the app's repositories for stand-ins
// that return fixed, invented people and balances, so logged-in screens can be
// rendered without Firebase. Used only by tool/preview; never by the app.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:friendify/core/constants/firestore_paths.dart';
import 'package:friendify/repositories/admin_repository.dart';
import 'package:friendify/repositories/call_repository.dart';
import 'package:friendify/repositories/history_repository.dart';
import 'package:friendify/repositories/social_repository.dart';
import 'package:friendify/repositories/user_repository.dart';
import 'package:friendify/repositories/wallet_repository.dart';
import 'package:friendify/services/call_session_manager.dart';
import 'package:friendify/services/firestore_service.dart';
import 'package:friendify/shared/models/app_user_model.dart';
import 'package:friendify/shared/models/call_model.dart';
import 'package:friendify/shared/models/social_post_model.dart';

const String sampleMyUid = 'preview-me';

final DateTime _now = DateTime.now();

AppUserModel sampleUser({
  required String uid,
  required String name,
  String bio = '',
  List<String> topics = const <String>[],
  List<String> languages = const <String>['English', 'Hindi'],
  bool isListener = true,
  bool isAvailable = true,
  int followers = 0,
  int level = 1,
  int rate = 5,
  double ratingAvg = 0,
  int ratingCount = 0,
  int credits = 0,
  int earnings = 0,
  List<String> following = const <String>[],
  List<String> favorites = const <String>[],
  String city = '',
}) {
  return AppUserModel(
    uid: uid,
    email: '$uid@example.com',
    displayName: name,
    credits: credits,
    reservedCredits: 0,
    earningsCredits: earnings,
    platformRevenueCredits: 0,
    photoURL: '',
    bio: bio,
    gender: '',
    city: city,
    state: '',
    country: 'India',
    topics: topics,
    languages: languages,
    isListener: isListener,
    isAvailable: isAvailable,
    followersCount: followers,
    level: level,
    listenerRate: rate,
    following: following,
    blocked: const <String>[],
    fcmTokens: const <String>[],
    favoriteListeners: favorites,
    activeCallId: '',
    ratingAvg: ratingAvg,
    ratingCount: ratingCount,
    ratingSum: (ratingAvg * ratingCount).round(),
    createdAt: _now.subtract(const Duration(days: 90)),
    lastSeen: _now,
  );
}

AppUserModel sampleMe = sampleUser(
  uid: sampleMyUid,
  name: 'Prashant',
  bio: 'Here to talk things through.',
  topics: const ['Work & career', 'Stress & anxiety'],
  isListener: false,
  credits: 450,
  earnings: 120,
  following: const ['l-meera'],
  favorites: const ['l-meera'],
  city: 'Delhi',
);

/// When true every screen shows a brand-new account: no bio, topics, money,
/// follows, posts, chats, calls or notifications.
bool previewNewUser = false;

final AppUserModel sampleNewMe = sampleUser(
  uid: sampleMyUid,
  name: 'Prashant',
  isListener: false,
);

/// When true names, balances and counts are very long, to check layouts.
bool previewLong = false;

const _longNames = <String, String>{
  'l-meera': 'Meenakshi Venkataraghavan',
  'l-arjun': 'Arjun Singh Chaudhary-Rathore',
  'l-kavya': 'Kavyashree Ramalingam',
  'l-rohan': 'Rohan Bhattacharya',
};

String _nameFor(String uid, String fallback) =>
    previewLong ? (_longNames[uid] ?? fallback) : fallback;

int _amt(int amount) => previewLong ? amount * 137 : amount;

/// Switches the sample people and money to very long values.
void applyLongContent() {
  previewLong = true;
  sampleMe = sampleMe.copyWith(
    displayName: 'Prashant Kumar Srivastava',
    credits: 125450,
    earningsCredits: 48250,
    followersCount: 12400,
  );
  sampleListeners = [
    for (final u in sampleListeners)
      u.copyWith(
        displayName: _nameFor(u.uid, u.displayName),
        followersCount: u.followersCount * 97,
        ratingCount: u.ratingCount * 53,
        city: u.city.isEmpty ? '' : 'Thiruvananthapuram',
      ),
  ];
}

AppUserModel get _meNow => previewNewUser ? sampleNewMe : sampleMe;

/// When true the list streams (feed, people, chats, notifications, calls,
/// transactions) fail, to preview each screen's error state.
bool previewErrors = false;

/// PREVIEW_LOADING=1: list streams never emit, to show loading states.
bool previewLoading = false;

Stream<T> _orError<T>(Stream<T> stream) => previewLoading
    ? StreamController<T>().stream
    : previewErrors
        ? Stream<T>.error(Exception('preview: could not load'))
        : stream;

/// Public details as the server mirror gives them (age, never the date).
AppUserModel _withDetails(AppUserModel u) =>
    AppUserModel.fromMap(<String, dynamic>{
      ...u.toMap(),
      'age': 28,
      'zodiac': 'Leo',
      'occupation': 'Working professional',
    });

List<AppUserModel> sampleListeners = <AppUserModel>[
  _withDetails(sampleUser(
    uid: 'l-meera',
    name: 'Meera',
    bio: 'I listen without judging. Happy to talk about work stress, '
        'relationships, or a day that just went wrong.',
    topics: const ['Stress & anxiety', 'Relationships', 'Just listening'],
    followers: 1280,
    level: 4,
    rate: 10,
    ratingAvg: 4.8,
    ratingCount: 214,
    city: 'Mumbai',
  )),
  sampleUser(
    uid: 'l-arjun',
    name: 'Arjun',
    bio: 'Career switches, exam pressure, family expectations.',
    topics: const ['Work & career', 'Study & exams', 'Family'],
    languages: const ['English', 'Hindi', 'Punjabi'],
    followers: 640,
    level: 3,
    rate: 5,
    ratingAvg: 4.6,
    ratingCount: 97,
    city: 'Chandigarh',
  ),
  sampleUser(
    uid: 'l-kavya',
    name: 'Kavya',
    bio: 'Going through a breakup or feeling alone? Let us talk.',
    topics: const ['Breakup', 'Loneliness'],
    languages: const ['English', 'Tamil'],
    followers: 312,
    level: 2,
    rate: 5,
    ratingAvg: 4.9,
    ratingCount: 41,
    city: 'Chennai',
  ),
  sampleUser(
    uid: 'l-rohan',
    name: 'Rohan',
    bio: 'New here. Good at listening.',
    topics: const ['Just listening'],
    isAvailable: false,
    followers: 18,
    level: 1,
    rate: 5,
  ),
];

class _PreviewUserRepository extends UserRepository {
  _PreviewUserRepository() : super.forTesting();

  @override
  String? get myUidOrNull => sampleMyUid;

  AppUserModel? _find(String uid) {
    if (uid == sampleMyUid) return _meNow;
    for (final user in sampleListeners) {
      if (user.uid == uid) return user;
    }
    return null;
  }

  @override
  Stream<AppUserModel?> watchMe() =>
      Stream<AppUserModel?>.value(previewMeReceivesCalls
          ? _meNow.copyWith(isListener: true, isAvailable: true)
          : _meNow);

  @override
  Future<AppUserModel?> getMe() async => _meNow;

  @override
  Stream<AppUserModel?> watchUser(String uid) {
    final u = _find(uid);
    if (previewBareProfile && u != null && uid != sampleMyUid) {
      return Stream<AppUserModel?>.value(
          u.copyWith(bio: '', ratingAvg: 0, ratingCount: 0, followersCount: 1));
    }
    return Stream<AppUserModel?>.value(u);
  }

  @override
  Future<AppUserModel?> getUser(String uid) async => _find(uid);

  @override
  Stream<List<AppUserModel>> watchAvailableListeners({int limit = 200}) =>
      _orError(_watchAvailableListenersImpl(limit: limit));

  Stream<List<AppUserModel>> _watchAvailableListenersImpl({int limit = 200}) =>
      Stream<List<AppUserModel>>.value(sampleListeners);

  @override
  Stream<List<Map<String, dynamic>>> watchListenerReviews(
    String listenerId, {
    int limit = 20,
  }) {
    if (previewBareProfile) {
      return Stream<List<Map<String, dynamic>>>.value(const []);
    }
    return Stream<List<Map<String, dynamic>>>.value(const [
      {
        'stars': 5,
        'comment': 'Really patient. I felt lighter after the call.',
      },
      {
        'stars': 4,
        'comment': 'Good listener, gave me space to think out loud.',
      },
    ]);
  }
}

class _PreviewCallRepository extends CallRepository {
  _PreviewCallRepository() : super.forTesting();

  @override
  Stream<Map<String, dynamic>> watchChatSessionForListener(String listenerId) {
    // Same shape the real repository emits when no chat exists yet.
    final ids = <String>[sampleMyUid, listenerId]..sort();
    final id =
        chatSessionIdForPair(speakerId: sampleMyUid, listenerId: listenerId);
    return Stream<Map<String, dynamic>>.value(<String, dynamic>{
      FirestorePaths.fieldChatSessionId: id,
      FirestorePaths.fieldSpeakerId: ids[0],
      FirestorePaths.fieldListenerId: ids[1],
      FirestorePaths.fieldPairUserA: ids[0],
      FirestorePaths.fieldPairUserB: ids[1],
      FirestorePaths.fieldParticipantIds: ids,
      FirestorePaths.fieldPairKey: id,
      FirestorePaths.fieldActualListenerId: listenerId,
      FirestorePaths.fieldChatStatus: FirestorePaths.chatStatusNone,
      FirestorePaths.fieldCallAllowed: false,
      FirestorePaths.fieldSpeakerBlocked: false,
      FirestorePaths.fieldListenerBlocked: false,
    });
  }

  @override
  Stream<List<Map<String, dynamic>>> watchCurrentUserChatSessions({
    int limit = 100,
  }) =>
      _orError(_watchCurrentUserChatSessionsImpl(limit: limit));

  Stream<List<Map<String, dynamic>>> _watchCurrentUserChatSessionsImpl({
    int limit = 100,
  }) =>
      Stream<List<Map<String, dynamic>>>.value(previewNewUser
          ? const <Map<String, dynamic>>[]
          : <Map<String, dynamic>>[
              {
                'speakerId': sampleMyUid,
                'listenerId': 'l-meera',
                'lastMessageText':
                    'Yes, I have a few minutes. Call when ready.',
                'lastMessageAtMs': _now
                    .subtract(const Duration(minutes: 12))
                    .millisecondsSinceEpoch,
                FirestorePaths.fieldSpeakerUnreadCount: 2,
              },
              {
                'speakerId': sampleMyUid,
                'listenerId': 'l-arjun',
                'lastMessageText': 'Good luck with the interview tomorrow!',
                'lastMessageAtMs': _now
                    .subtract(const Duration(minutes: 300))
                    .millisecondsSinceEpoch,
              },
              {
                'speakerId': sampleMyUid,
                'listenerId': 'l-kavya',
                'lastMessageText': 'Take care. Message me any time.',
                'lastMessageAtMs': _now
                    .subtract(const Duration(minutes: 3000))
                    .millisecondsSinceEpoch,
              },
            ]);

  @override
  Future<String> ensureChatSessionByPair({
    required String speakerId,
    required String listenerId,
  }) async =>
      chatSessionIdForPair(speakerId: speakerId, listenerId: listenerId);

  @override
  Future<Map<String, dynamic>> getChatSessionByPair({
    required String speakerId,
    required String listenerId,
  }) async =>
      sampleChatSession(speakerId: speakerId, listenerId: listenerId);

  @override
  Stream<Map<String, dynamic>> watchChatSessionByPair({
    required String speakerId,
    required String listenerId,
  }) =>
      Stream<Map<String, dynamic>>.value(
        sampleChatSession(speakerId: speakerId, listenerId: listenerId),
      );

  @override
  Future<List<CallModel>> fetchRecentCalls({int limit = 50}) async =>
      const <CallModel>[];
}

/// When true the signed-in sample user has Receive calls switched on.
bool previewMeReceivesCalls = false;

/// When true profile previews show someone with no posts, bio or reviews.
bool previewBareProfile = false;

/// When true the Home feed preview shows no posts (empty state).
bool previewEmptyFeed = false;

/// When true sample posts are text-only "thoughts" (no photo).
bool previewThoughtPosts = false;

class _PreviewSocialRepository extends SocialRepository {
  _PreviewSocialRepository() : super.forTesting();

  SocialPostModel _post(String id, AppUserModel owner, String caption,
      int likes, int comments, int hoursAgo) {
    return SocialPostModel(
      postId: id,
      ownerId: owner.uid,
      ownerName: owner.displayName,
      ownerPhotoURL: '',
      caption: caption,
      imageURL: previewThoughtPosts ? '' : 'https://preview.invalid/photo.png',
      imagePath: '',
      isStory: false,
      likeCount: likes,
      commentCount: comments,
      shareCount: 0,
      createdAtMs:
          _now.subtract(Duration(hours: hoursAgo)).millisecondsSinceEpoch,
      expiresAtMs: 0,
    );
  }

  @override
  Stream<List<SocialPostModel>> watchFeedPosts({int limit = 60}) =>
      _orError(_watchFeedPostsImpl(limit: limit));

  Stream<List<SocialPostModel>> _watchFeedPostsImpl({int limit = 60}) {
    if (previewEmptyFeed || previewNewUser) {
      return Stream<List<SocialPostModel>>.value(const []);
    }
    return Stream<List<SocialPostModel>>.value([
      _post('p1', sampleListeners[0],
          'Small reminder: you do not have to fix everything today.', 48, 6, 2),
      _post('p2', sampleListeners[1],
          'Exam week? Ten slow breaths before you open the paper.', 23, 3, 7),
      _post(
          'p3',
          sampleListeners[2],
          'Feeling lonely in a full room is more common than you think.',
          31,
          9,
          20),
    ]);
  }

  @override
  Stream<List<SocialPostModel>> watchUserPosts(String ownerId,
      {int limit = 60}) {
    if (previewNewUser || previewBareProfile) {
      return Stream<List<SocialPostModel>>.value(const []);
    }
    const captions = [
      'A small win today. I finally said no.',
      'Breathing for 2 minutes really helps.',
      'You are not alone in this.',
      'Sunday walk, clear head.',
      'Thank you for 1k followers!',
      'Tea and a long talk.',
      'Rest is also progress.',
    ];
    return Stream<List<SocialPostModel>>.value([
      for (var i = 0; i < captions.length; i++)
        SocialPostModel(
          postId: 'u$i',
          ownerId: ownerId,
          ownerName: '',
          ownerPhotoURL: '',
          caption: captions[i],
          imageURL: '',
          imagePath: '',
          isStory: false,
          likeCount: 12 + i * 7,
          commentCount: i,
          shareCount: 0,
          createdAtMs:
              _now.subtract(Duration(hours: 5 + i * 20)).millisecondsSinceEpoch,
          expiresAtMs: 0,
        ),
    ]);
  }

  SocialNotificationModel _note(
      String id, String type, AppUserModel actor, String text, int hoursAgo,
      {bool read = true}) {
    return SocialNotificationModel(
      notificationId: id,
      type: type,
      actorId: actor.uid,
      actorName: actor.displayName,
      actorPhotoURL: '',
      postId: '',
      postImageURL: '',
      text: text,
      read: read,
      createdAtMs:
          _now.subtract(Duration(hours: hoursAgo)).millisecondsSinceEpoch,
    );
  }

  @override
  Stream<List<SocialNotificationModel>> watchNotifications({int limit = 60}) =>
      _orError(_watchNotificationsImpl(limit: limit));

  Stream<List<SocialNotificationModel>> _watchNotificationsImpl(
      {int limit = 60}) {
    if (previewNewUser) {
      return Stream<List<SocialNotificationModel>>.value(const []);
    }
    return Stream<List<SocialNotificationModel>>.value([
      _note('n1', 'post_comment', sampleListeners[0],
          'This really helped me today.', 1,
          read: false),
      _note('n2', 'post_like', sampleListeners[1], '', 4, read: false),
      _note('n3', 'post_share', sampleListeners[2], '', 30),
    ]);
  }

  @override
  Stream<int> watchUnreadNotificationCount({int limit = 99}) =>
      Stream<int>.value(previewNewUser ? 0 : 2);

  @override
  Stream<SocialPostModel?> watchPost(String postId) => watchFeedPosts()
      .map((posts) => posts.where((p) => p.postId == postId).firstOrNull);

  @override
  Stream<List<SocialCommentModel>> watchComments(String postId,
          {int limit = 100}) =>
      Stream<List<SocialCommentModel>>.value([
        SocialCommentModel(
          commentId: 'c1',
          uid: 'l-arjun',
          displayName: 'Arjun',
          photoURL: '',
          text: 'Needed to hear this today.',
          createdAtMs:
              _now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch,
        ),
      ]);

  @override
  Stream<bool> watchPostLikedByMe(String postId) =>
      Stream<bool>.value(postId == 'p1');

  @override
  Stream<bool> watchPostSavedByMe(String postId) => Stream<bool>.value(false);
}

class _PreviewHistoryRepository extends HistoryRepository {
  _PreviewHistoryRepository() : super.forTesting();

  CallHistoryItem _item(
      String id, String name, int seconds, int amount, int hoursAgo,
      {bool incoming = false, bool answered = true}) {
    return CallHistoryItem(
      callId: id,
      isIncoming: incoming,
      name: _nameFor('l-${name.toLowerCase()}', name),
      seconds: seconds,
      amount: _amt(amount),
      endedAtMs:
          _now.subtract(Duration(hours: hoursAgo)).millisecondsSinceEpoch,
      listenerCredited: false,
      status: FirestorePaths.statusEnded,
      endedReason: '',
      rejectedReason: '',
      wasAnswered: answered,
    );
  }

  @override
  Stream<List<CallHistoryItem>> watchMyCallHistory({int limit = 200}) =>
      _orError(_watchMyCallHistoryImpl(limit: limit));

  Stream<List<CallHistoryItem>> _watchMyCallHistoryImpl({int limit = 200}) {
    if (previewNewUser) {
      return Stream<List<CallHistoryItem>>.value(const []);
    }
    return Stream<List<CallHistoryItem>>.value([
      _item('c1', 'Meera', 742, 130, 3),
      _item('c2', 'Arjun', 305, 30, 26),
      _item('c3', 'Kavya', 0, 0, 50, answered: false),
    ]);
  }
}

class _PreviewWalletRepository extends WalletRepository {
  _PreviewWalletRepository() : super.forTesting();

  @override
  String? get myUidOrNull => sampleMyUid;

  @override
  Stream<AppUserModel?> watchMyWallet() => Stream<AppUserModel?>.value(_meNow);

  Map<String, dynamic> _tx(
      String type, String direction, int amount, int hoursAgo) {
    return <String, dynamic>{
      FirestorePaths.fieldTransactionType: type,
      FirestorePaths.fieldTransactionDirection: direction,
      FirestorePaths.fieldTransactionAmount: _amt(amount),
      FirestorePaths.fieldTransactionCurrency: 'INR',
      FirestorePaths.fieldTransactionStatus: 'completed',
      FirestorePaths.fieldTransactionCreatedAt:
          Timestamp.fromDate(_now.subtract(Duration(hours: hoursAgo))),
    };
  }

  @override
  Stream<List<Map<String, dynamic>>> watchMyTransactions({int limit = 100}) =>
      _orError(_watchMyTransactionsImpl(limit: limit));

  Stream<List<Map<String, dynamic>>> _watchMyTransactionsImpl(
      {int limit = 100}) {
    if (previewNewUser) {
      return Stream<List<Map<String, dynamic>>>.value(const []);
    }
    return Stream<List<Map<String, dynamic>>>.value([
      _tx(FirestorePaths.txTypeCallCharge, FirestorePaths.txDirectionDebit, 130,
          3),
      _tx(FirestorePaths.txTypeTopup, FirestorePaths.txDirectionCredit, 500, 5),
      _tx(FirestorePaths.txTypeCallCharge, FirestorePaths.txDirectionDebit, 30,
          26),
      _tx(FirestorePaths.txTypeCallEarning, FirestorePaths.txDirectionCredit,
          120, 49),
    ]);
  }

  @override
  Stream<List<CallModel>> watchMyListenerCalls({int limit = 200}) =>
      Stream<List<CallModel>>.value(const <CallModel>[]);

  @override
  Stream<List<Map<String, dynamic>>> watchMyWithdrawals({int limit = 50}) =>
      Stream<List<Map<String, dynamic>>>.value(const []);

  @override
  Stream<List<Map<String, dynamic>>> watchMyPaymentOrders({int limit = 50}) =>
      Stream<List<Map<String, dynamic>>>.value(const []);
}

class _PreviewAdminRepository extends AdminRepository {
  _PreviewAdminRepository() : super.forTesting();

  @override
  Future<bool> isCurrentUserAdmin() async => false;
}

/// Points every repository at the sample data. Call once before pumping.
void installSampleData() {
  FirestoreService.debugUidOverride = sampleMyUid;
  UserRepository.instance = _PreviewUserRepository();
  CallRepository.instance = _PreviewCallRepository();
  SocialRepository.instance = _PreviewSocialRepository();
  HistoryRepository.instance = _PreviewHistoryRepository();
  WalletRepository.instance = _PreviewWalletRepository();
  AdminRepository.instance = _PreviewAdminRepository();
}

/// A connected call with Meera, two minutes in. Presents fixed state only; it
/// never joins a channel or bills anything.
class PreviewCallSession extends CallSessionManager {
  PreviewCallSession() : super.forTesting();

  @override
  bool get active => true;
  @override
  bool get iAmCaller => true;
  @override
  bool get joined => true;
  @override
  bool get remoteConnected => true;
  @override
  bool get ending => false;
  @override
  int get remoteUid => 2;
  @override
  int get seconds => 138;
  @override
  int get reconnectRemaining => 0;
  @override
  String get status => FirestorePaths.statusAccepted;
  @override
  CallState get state => CallState.connected;
  @override
  Map<String, dynamic> get call => <String, dynamic>{
        FirestorePaths.fieldCallerId: sampleMyUid,
        FirestorePaths.fieldCallerName: 'Prashant',
        FirestorePaths.fieldCalleeId: 'l-meera',
        FirestorePaths.fieldCalleeName: 'Meera',
        FirestorePaths.fieldStatus: FirestorePaths.statusAccepted,
        FirestorePaths.fieldSpeakerRate: 10,
        FirestorePaths.fieldListenerPayoutRate: 8,
        FirestorePaths.fieldStartedAt: Timestamp.fromDate(
          _now.subtract(const Duration(seconds: 138)),
        ),
      };
}

/// A complete, active conversation between the sample user and a listener.
Map<String, dynamic> sampleChatSession({
  required String speakerId,
  required String listenerId,
}) {
  final docId = CallRepository.instance
      .chatSessionIdForPair(speakerId: speakerId, listenerId: listenerId);
  final ids = <String>[speakerId, listenerId]..sort();
  return <String, dynamic>{
    'exists': true,
    'docId': docId,
    'canonicalDocId': docId,
    FirestorePaths.fieldChatSessionId: docId,
    'participantIds': ids,
    'pairUserA': ids[0],
    'pairUserB': ids[1],
    FirestorePaths.fieldSpeakerId: speakerId,
    FirestorePaths.fieldListenerId: listenerId,
    'actualListenerId': listenerId,
    'requesterId': speakerId,
    'responderId': listenerId,
    FirestorePaths.fieldChatStatus: FirestorePaths.chatStatusActive,
    FirestorePaths.fieldLastMessageText: 'Yes, please!',
    '_contractComplete': true,
    '_directionComplete': true,
  };
}

Map<String, dynamic> _msg(String from, String to, String text, int minsAgo) {
  final at = _now.subtract(Duration(minutes: minsAgo));
  return <String, dynamic>{
    FirestorePaths.fieldMessageText: text,
    FirestorePaths.fieldMessageType: FirestorePaths.messageTypeText,
    FirestorePaths.fieldMessageSenderId: from,
    FirestorePaths.fieldMessageReceiverId: to,
    FirestorePaths.fieldMessageCreatedAt: Timestamp.fromDate(at),
    FirestorePaths.fieldMessageCreatedAtMs: at.millisecondsSinceEpoch,
    FirestorePaths.fieldMessageSeen: true,
  };
}

/// Sample messages for the chat preview, oldest first.
final List<Map<String, dynamic>> sampleMessages = <Map<String, dynamic>>[
  _msg(sampleMyUid, 'l-meera', 'Hi Meera, are you free to talk?', 14),
  _msg('l-meera', sampleMyUid, 'Yes, I have a few minutes.', 13),
  _msg(sampleMyUid, 'l-meera',
      'Work has been heavy this week and I cannot switch off.', 12),
  _msg('l-meera', sampleMyUid,
      'That sounds exhausting. Do you want to talk it through on a call?', 11),
  _msg(sampleMyUid, 'l-meera', 'Yes, please!', 10),
];

/// An outgoing call to Meera that has been ringing for a few seconds.
final Map<String, dynamic> sampleRingingCall = <String, dynamic>{
  FirestorePaths.fieldCallerId: sampleMyUid,
  FirestorePaths.fieldCallerName: 'Prashant',
  FirestorePaths.fieldCalleeId: 'l-meera',
  FirestorePaths.fieldCalleeName: 'Meera',
  FirestorePaths.fieldStatus: FirestorePaths.statusRinging,
  FirestorePaths.fieldSpeakerRate: 10,
  FirestorePaths.fieldListenerPayoutRate: 8,
  FirestorePaths.fieldCreatedAt:
      Timestamp.fromDate(_now.subtract(const Duration(seconds: 8))),
};

/// A finished twelve-minute call with Meera, ready to be rated.
final Map<String, dynamic> sampleEndedCall = <String, dynamic>{
  FirestorePaths.fieldCallerId: sampleMyUid,
  FirestorePaths.fieldCallerName: 'Prashant',
  FirestorePaths.fieldCalleeId: 'l-meera',
  FirestorePaths.fieldCalleeName: 'Meera',
  FirestorePaths.fieldStatus: FirestorePaths.statusEnded,
  FirestorePaths.fieldSpeakerRate: 10,
  FirestorePaths.fieldListenerPayoutRate: 8,
  FirestorePaths.fieldEndedSeconds: 742,
  FirestorePaths.fieldSpeakerCharge: 120,
  FirestorePaths.fieldListenerPayout: 96,
};

/// The first sample feed post, for the post detail preview.
SocialPostModel get samplePost => SocialPostModel(
      postId: 'p1',
      ownerId: 'l-meera',
      ownerName: 'Meera',
      ownerPhotoURL: '',
      caption: 'Small reminder: you do not have to fix everything today.',
      imageURL: previewThoughtPosts ? '' : 'https://preview.invalid/photo.png',
      imagePath: '',
      isStory: false,
      likeCount: 48,
      commentCount: 1,
      shareCount: 0,
      createdAtMs:
          _now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
      expiresAtMs: 0,
    );
