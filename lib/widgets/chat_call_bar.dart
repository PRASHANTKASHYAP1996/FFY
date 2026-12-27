import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import '../services/call_session_manager.dart';

/// The green bar over a chat while its two people are on a call together.
class ChatCallBar extends StatelessWidget {
  const ChatCallBar({super.key, required this.session, required this.onReturn});

  final CallSessionManager session;
  final VoidCallback onReturn;

  static String labelFor(CallSessionManager session) {
    if (session.state == CallState.ending) return 'Ending call…';
    if (session.state == CallState.reconnecting) return 'Reconnecting…';
    if (!session.joined) return 'Connecting…';
    final mm = (session.seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (session.seconds % 60).toString().padLeft(2, '0');
    return 'On call  $mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.blue,
      child: InkWell(
        onTap: onReturn,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
          child: Row(
            children: [
              const Icon(Icons.call_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedBuilder(
                  animation: session,
                  builder: (_, __) => Text(
                    labelFor(session),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: onReturn,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppPalette.blue,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'Return to call',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
