import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import '../core/theme/app_type.dart';

/// Shown the moment a listener answers from a notification, until the server
/// confirms the call and the real call screen takes over. The photo, name and
/// End call button sit exactly where the call screen puts them.
class CallConnectingScreen extends StatelessWidget {
  static const String routeName = '/call-connecting';

  const CallConnectingScreen({
    super.key,
    required this.callerName,
    required this.onEnd,
    this.problem,
  });

  /// Empty until the caller's name is known.
  final ValueListenable<String> callerName;

  /// Why the call could not open. Empty while it is still connecting.
  final ValueListenable<String>? problem;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back does nothing here: End call is the only way out.
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0A3A31),
        appBar: AppBar(
          title: const Text('Voice call'),
          centerTitle: true,
          automaticallyImplyLeading: false,
          titleTextStyle: Theme.of(context)
              .appBarTheme
              .titleTextStyle
              ?.copyWith(color: Colors.white),
          backgroundColor: Colors.transparent,
          elevation: 0,
          foregroundColor: Colors.white,
          systemOverlayStyle: AppPalette.overlayCall,
        ),
        body: Container(
          decoration: const BoxDecoration(gradient: AppPalette.callGradient),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: ValueListenableBuilder<String>(
                        valueListenable: callerName,
                        builder: (context, value, _) => _person(value.trim()),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      backgroundColor: const Color(0xFFC8363B),
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: onEnd,
                    icon: const Icon(Icons.call_end_rounded),
                    label: const Text(
                      'End call',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  // The call screen has a 48px text button here. Keeping the
                  // space stops End call from moving when that screen opens.
                  const SizedBox(height: 52),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _person(String name) {
    return Column(
      children: [
        const SizedBox(height: 8),
        Container(
          width: 148,
          height: 148,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.30),
              width: 2,
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.92),
            ),
            alignment: Alignment.center,
            child: name.isEmpty
                ? const Icon(
                    Icons.person_rounded,
                    size: 64,
                    color: AppPalette.blue,
                  )
                : Text(
                    name.characters.first.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 54,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.blue,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          name.isEmpty ? 'Friendify call' : name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppType.h1.copyWith(color: Colors.white),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder<String>(
          valueListenable: problem ?? _noProblem,
          builder: (context, value, _) =>
              value.isEmpty ? _connecting() : _problem(value),
        ),
      ],
    );
  }

  static final ValueNotifier<String> _noProblem = ValueNotifier<String>('');

  Widget _problem(String message) {
    return Semantics(
      liveRegion: true,
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _connecting() {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: Color(0xFFFFC26B),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Connecting…',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.86),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text(
          'This takes a few seconds.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: Colors.white.withValues(alpha: 0.72),
          ),
        ),
      ],
    );
  }
}
