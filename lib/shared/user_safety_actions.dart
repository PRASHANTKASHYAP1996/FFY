import 'package:flutter/material.dart';

import 'models/app_user_model.dart';

enum UserSafetyAction {
  reportUser,
  blockUser,
  help,
}

/// Listed first and shown in red so it is easy to find.
const String kChildSafetyReportReason = 'Child safety concern';

/// Red used for the child safety report option.
const Color kChildSafetyReportColor = Color(0xFFB3261E);

const List<String> kUserSafetyReportReasons = <String>[
  kChildSafetyReportReason,
  'Harassment',
  'Unsafe content',
  'Scam or money request',
  'Payment issue',
  'Inappropriate behavior',
  'Threats or violence',
  'Other',
];

String userSafetyDisplayName(
  AppUserModel? user, {
  String fallback = 'this user',
}) {
  final name = (user?.safeDisplayName ?? '').trim();
  return name.isEmpty ? fallback : name;
}

bool userSafetyBlockApplies({
  required String myUid,
  required String otherUserId,
  required List<String> myBlockedUserIds,
  required List<String> otherBlockedUserIds,
}) {
  final safeMyUid = myUid.trim();
  final safeOtherUserId = otherUserId.trim();

  if (safeMyUid.isEmpty || safeOtherUserId.isEmpty) return false;

  final meBlockedOther = myBlockedUserIds.any(
    (id) => id.trim() == safeOtherUserId,
  );
  final otherBlockedMe = otherBlockedUserIds.any(
    (id) => id.trim() == safeMyUid,
  );

  return meBlockedOther || otherBlockedMe;
}

/// Lets the person pick why they are reporting. Fits small phones: the list
/// scrolls inside the sheet instead of running off the screen.
Future<String?> showUserSafetyReportReasonSheet(
  BuildContext context, {
  String title = 'Report user',
  String subtitle = 'Tell us what happened. They won\u2019t know it was you.',
}) {
  const ink = Color(0xFF243440);
  const grey = Color(0xFF5F6C74);
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Column(
            key: const ValueKey('report_reason_sheet'),
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 13, color: grey),
              ),
              const SizedBox(height: 12),
              ...kUserSafetyReportReasons.map((reason) {
                final childSafety = reason == kChildSafetyReportReason;
                return ListTile(
                  key: childSafety
                      ? const ValueKey('report_reason_child_safety')
                      : null,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  minVerticalPadding: 10,
                  leading: Icon(
                    childSafety
                        ? Icons.gpp_maybe_outlined
                        : Icons.flag_outlined,
                    color: childSafety ? kChildSafetyReportColor : grey,
                  ),
                  title: Text(
                    reason,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: childSafety ? kChildSafetyReportColor : ink,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: grey),
                  onTap: () => Navigator.pop(sheetContext, reason),
                );
              }),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<bool> showBlockUserConfirmationDialog(
  BuildContext context, {
  required String userName,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('Block user'),
        content: Text(
          'Block $userName?\n\n'
          'Blocking disables chat and calling for this conversation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Block user'),
          ),
        ],
      );
    },
  );

  return result == true;
}
