import '../core/constants/firestore_paths.dart';

/// Whether [callerId] may call the other person of this chat. Each direction
/// needs its own yes. Null for chats from before the server kept that list:
/// there one yes follows from the other fields.
bool? sessionApprovesCaller(Map<String, dynamic> session, String callerId) {
  final approved = session[FirestorePaths.fieldApprovedCallerIds];
  if (approved is! List) return null;
  final safeCallerId = callerId.trim();
  return safeCallerId.isNotEmpty && approved.contains(safeCallerId);
}

/// The chat page shows one thing about calls at a time. With a yes possible in
/// both directions, this picks what matters to [myUid]: a request to answer
/// first, then being allowed to call, then an own request, then the other
/// person being allowed to call.
Map<String, dynamic> sessionAsSeenBy(
  Map<String, dynamic> session, {
  required String myUid,
  required String otherUid,
}) {
  if (myUid.isEmpty || otherUid.isEmpty || myUid == otherUid) return session;
  final iMayCall = sessionApprovesCaller(session, myUid);
  final otherMayCall = sessionApprovesCaller(session, otherUid);
  if (iMayCall == null || otherMayCall == null) return session;

  final open = session[FirestorePaths.fieldCallRequestOpen] == true;
  final askedBy =
      (session[FirestorePaths.fieldRequesterId] ?? '').toString().trim();

  Map<String, dynamic> view(String caller, {required bool waiting}) {
    final listener = caller == myUid
        ? otherUid
        : caller == otherUid
            ? myUid
            : '';
    final none = caller.isEmpty;
    return <String, dynamic>{
      ...session,
      if (session[FirestorePaths.fieldChatStatus] !=
          FirestorePaths.chatStatusBlocked)
        FirestorePaths.fieldChatStatus: none || waiting
            ? FirestorePaths.chatStatusPending
            : FirestorePaths.chatStatusAccepted,
      FirestorePaths.fieldCallAllowed: !none && !waiting,
      FirestorePaths.fieldCallRequestOpen: waiting,
      FirestorePaths.fieldCallRequestedBy: caller,
      FirestorePaths.fieldRequesterId: caller,
      FirestorePaths.fieldResponderId: listener,
      FirestorePaths.fieldPendingFor: waiting ? listener : '',
      if (!none) FirestorePaths.fieldActualListenerId: listener,
    };
  }

  if (open && askedBy == otherUid && !otherMayCall) {
    return view(otherUid, waiting: true);
  }
  if (iMayCall) return view(myUid, waiting: false);
  if (open && askedBy == myUid) return view(myUid, waiting: true);
  if (otherMayCall) return view(otherUid, waiting: false);
  return view('', waiting: false);
}
