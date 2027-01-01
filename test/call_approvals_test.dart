import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/repositories/call_repository.dart';
import 'package:friendify/repositories/user_repository.dart';
import 'package:friendify/screens/create_profile_step.dart';
import 'package:friendify/shared/call_approvals.dart';
import 'package:friendify/shared/earnings_hold.dart';
import 'package:friendify/shared/models/app_user_model.dart';
import 'package:friendify/widgets/withdraw_sheet.dart';

Map<String, dynamic> _chat(
  List<String>? approved, {
  bool open = false,
  String askedBy = '',
}) =>
    <String, dynamic>{
      'exists': true,
      'speakerId': 'a',
      'listenerId': 'b',
      'pairUserA': 'a',
      'pairUserB': 'b',
      'pairKey': 'a_b',
      'participantIds': ['a', 'b'],
      'status': 'accepted',
      'actualListenerId': 'b',
      'callRequestOpen': open,
      'requesterId': askedBy,
      if (approved != null) 'approvedCallerIds': approved,
    };

class _Users extends UserRepository {
  _Users() : super.forTesting();
  int saves = 0;

  @override
  Future<void> saveProfileBasics({
    required String displayName,
    required String birthDate,
    required String zodiac,
    required String gender,
    required String occupation,
    required String country,
    String state = '',
    required String city,
  }) async {
    saves++;
  }
}

void main() {
  // What the chat page makes of it: who would call, allowed or still asking.
  String seen(Map<String, dynamic> chat, {String me = 'a'}) {
    final view = sessionAsSeenBy(
      chat,
      myUid: me,
      otherUid: me == 'a' ? 'b' : 'a',
    );
    return '${view['requesterId']} ${view['callAllowed'] == true ? 'may call' : view['callRequestOpen'] == true ? 'asks' : '-'} ${view['status']}';
  }

  test('each person sees what matters to them', () {
    expect(seen(_chat(['a'])), 'a may call accepted');
    expect(seen(_chat(['a']), me: 'b'), 'a may call accepted');
    expect(seen(_chat(['a', 'b'])), 'a may call accepted');
    expect(seen(_chat(['a', 'b']), me: 'b'), 'b may call accepted');

    final bAsksBack = _chat(['a'], open: true, askedBy: 'b');
    expect(seen(bAsksBack), 'b asks pending');
    expect(seen(bAsksBack, me: 'b'), 'b asks pending');
    expect(seen(_chat([])), ' - pending', reason: 'a no is not a yes');
  });

  test('chats from before the list are left as they are', () {
    final old = _chat(null);
    expect(sessionApprovesCaller(old, 'a'), isNull);
    expect(sessionAsSeenBy(old, myUid: 'a', otherUid: 'b'), same(old));
  });

  test('calling is allowed for exactly the approved people', () {
    bool may(Map<String, dynamic> chat, String speaker, String listener) =>
        CallRepository.instance.sessionAllowsCallForDirection(
          session: chat,
          speakerId: speaker,
          listenerId: listener,
        );
    expect(may(_chat(['a', 'b']), 'a', 'b'), true);
    expect(may(_chat(['a', 'b']), 'b', 'a'), true);
    expect(may(_chat(['a']), 'b', 'a'), false);
    expect(may(_chat([]), 'a', 'b'), false);
    expect(may(_chat(null), 'a', 'b'), true);
  });

  test('permission comes before money', () {
    AppUserModel user(String uid) => AppUserModel.fromMap({
          'uid': uid,
          'displayName': uid,
          'listenerRate': 10,
          'credits': 0,
        });
    String reason(bool allowed) => CallRepository.instance
        .callReadinessForKnownUsers(
          me: user('a'),
          listener: user('b'),
          hasCallAccess: allowed,
        )
        .reason;
    expect(reason(false), 'call_access_not_accepted');
    expect(reason(true), 'insufficient_credits');
  });

  test('earnings taken back are not shown as waiting', () {
    Map<String, dynamic> tx(String type, String callId, int amount) => {
          'type': type,
          'callId': callId,
          'amount': amount,
          'createdAt': DateTime.now(),
        };
    expect(
      heldEarnings(
        transactions: [
          tx('earning_reversal', 'c1', -60),
          tx('earning_reversal', 'old', -20),
          tx('call_earning', 'c1', 60),
          tx('call_earning', 'c2', 40),
        ],
        earningsCredits: 100,
      ),
      40,
    );
  });

  testWidgets('withdrawals ask for a UPI ID only', (t) async {
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: WithdrawSheet(amount: 300))),
    );
    expect(find.byType(TextField), findsOneWidget);
    expect(find.textContaining('bank'), findsNothing);
    await t.tap(find.byKey(const ValueKey('withdraw_request')));
    await t.pump();
    expect(find.text('Enter a UPI ID like name@okaxis.'), findsOneWidget);
  });

  testWidgets('page 1 of sign-up works again after Back', (t) async {
    final users = _Users();
    UserRepository.instance = users;
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.8;
    addTearDown(t.view.reset);
    var saved = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CreateProfileStep(
          me: AppUserModel.fromMap(const {
            'uid': 'a',
            'displayName': 'Asha Rao',
            'birthDate': '1995-05-05',
          }),
          onSaved: (_) => saved++,
        ),
      ),
    ));
    await t.pump();
    for (var i = 1; i <= 2; i++) {
      await t.ensureVisible(find.text('Continue'));
      await t.tap(find.text('Continue'));
      await t.pump();
      await t.pump();
      expect(saved, i);
      expect(users.saves, i);
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
