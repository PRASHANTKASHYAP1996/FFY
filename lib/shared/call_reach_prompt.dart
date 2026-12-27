import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_palette.dart';
import '../services/permissions_service.dart';

/// Whether a locked or sleeping phone can ring for and answer calls.
class CallReachStatus {
  const CallReachStatus({
    required this.microphone,
    required this.fullScreen,
    required this.battery,
  });

  /// Microphone allowed. Android can't ask for it over the lock screen.
  final bool microphone;

  /// "Full screen notifications" allowed: the ring wakes a locked phone.
  final bool fullScreen;

  /// Friendify may always run in the background (no battery limits).
  final bool battery;

  bool get allDone => microphone && fullScreen && battery;
}

/// "Make sure calls reach you" popup for people receiving calls.
class CallReachPrompt {
  CallReachPrompt._();

  static const MethodChannel _channel =
      MethodChannel('friendify/native_call_bridge');
  static const String _lastShownDayKey = 'call_reach_prompt_last_day';
  static bool _open = false;

  static Future<CallReachStatus> status() async {
    if (defaultTargetPlatform != TargetPlatform.android || kIsWeb) {
      return const CallReachStatus(
          microphone: true, fullScreen: true, battery: true);
    }
    final microphone = await _microphoneAllowed();
    try {
      final raw = await _channel.invokeMethod<dynamic>('getCallReachStatus');
      if (raw is Map) {
        return CallReachStatus(
          microphone: microphone,
          fullScreen: raw['fullScreen'] != false,
          battery: raw['battery'] != false,
        );
      }
    } catch (_) {
      // Older native side: nothing to ask.
    }
    return CallReachStatus(
        microphone: microphone, fullScreen: true, battery: true);
  }

  static Future<bool> _microphoneAllowed() async {
    try {
      return await Permission.microphone.isGranted;
    } catch (_) {
      return true;
    }
  }

  static Future<void> requestMicrophone() async {
    try {
      await PermissionsService.requestMicrophone();
    } catch (_) {}
  }

  /// When someone turns on receiving calls.
  static Future<void> showIfNeeded(BuildContext context) async {
    final s = await status();
    if (s.allDone || !context.mounted) return;
    await _show(context, s);
  }

  /// On app open: at most once a day.
  static Future<void> showDailyIfNeeded(BuildContext context) async {
    final s = await status();
    if (s.allDone || !context.mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final today = dayKey(DateTime.now());
    if (prefs.getString(_lastShownDayKey) == today) return;
    if (!context.mounted) return;
    await prefs.setString(_lastShownDayKey, today);
    if (!context.mounted) return;
    await _show(context, s);
  }

  @visibleForTesting
  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Future<void> _show(BuildContext context, CallReachStatus s) async {
    if (_open) return;
    _open = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => CallReachDialog(initial: s),
      );
    } finally {
      _open = false;
    }
  }

  static Future<void> openFullScreenSettings() async {
    try {
      await _channel.invokeMethod<bool>('openFullScreenCallSettings');
    } catch (_) {}
  }

  static Future<void> requestRunInBackground() async {
    try {
      await _channel.invokeMethod<bool>('requestRunInBackground');
    } catch (_) {}
  }
}

class CallReachDialog extends StatefulWidget {
  const CallReachDialog({
    super.key,
    required this.initial,
    this.loadStatus = CallReachPrompt.status,
    this.onAllowMicrophone = CallReachPrompt.requestMicrophone,
    this.onAllowFullScreen = CallReachPrompt.openFullScreenSettings,
    this.onAllowBattery = CallReachPrompt.requestRunInBackground,
  });

  final CallReachStatus initial;
  final Future<CallReachStatus> Function() loadStatus;
  final Future<void> Function() onAllowMicrophone;
  final Future<void> Function() onAllowFullScreen;
  final Future<void> Function() onAllowBattery;

  @override
  State<CallReachDialog> createState() => _CallReachDialogState();
}

class _CallReachDialogState extends State<CallReachDialog>
    with WidgetsBindingObserver {
  late CallReachStatus _s = widget.initial;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from Android's settings screen: see what changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final s = await widget.loadStatus();
    if (!mounted) return;
    setState(() => _s = s);
    if (s.allDone) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppPalette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.phone_in_talk_outlined,
                    color: Color(0xFF633806), size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Make sure calls reach you',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF633806),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              '3 quick steps, like WhatsApp.',
              style: TextStyle(fontSize: 14, color: AppPalette.textSecondary),
            ),
            const SizedBox(height: 10),
            _StepRow(
              key: const ValueKey('call_reach_microphone'),
              icon: Icons.mic_none_rounded,
              label: 'Allow microphone',
              hint: 'Choose “While using the app”',
              done: _s.microphone,
              onAllow: () async {
                await widget.onAllowMicrophone();
                await _refresh();
              },
            ),
            _StepRow(
              key: const ValueKey('call_reach_full_screen'),
              icon: Icons.lock_open_outlined,
              label: 'Show calls on lock screen',
              done: _s.fullScreen,
              onAllow: widget.onAllowFullScreen,
            ),
            _StepRow(
              key: const ValueKey('call_reach_battery'),
              icon: Icons.battery_charging_full_outlined,
              label: 'Let Friendify run in background',
              done: _s.battery,
              onAllow: () async {
                await widget.onAllowBattery();
                await _refresh();
              },
            ),
            Align(
              alignment: Alignment.center,
              child: TextButton(
                key: const ValueKey('call_reach_later'),
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text(
                  'Later',
                  style: TextStyle(color: AppPalette.textSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    super.key,
    required this.icon,
    required this.label,
    this.hint = '',
    required this.done,
    required this.onAllow,
  });

  final IconData icon;
  final String label;
  final String hint;
  final bool done;
  final Future<void> Function() onAllow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppPalette.divider)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppPalette.textPrimary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                      fontSize: 15, color: AppPalette.textPrimary),
                ),
                if (hint.isNotEmpty && !done)
                  Text(
                    hint,
                    style: const TextStyle(
                        fontSize: 12.5, color: AppPalette.textSecondary),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (done)
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check, size: 18, color: AppPalette.blue),
                SizedBox(width: 4),
                Text('Done',
                    style: TextStyle(
                        color: AppPalette.blue, fontWeight: FontWeight.w600)),
              ],
            )
          else
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppPalette.blue,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                minimumSize: const Size(0, 36),
              ),
              onPressed: onAllow,
              child: const Text('Allow'),
            ),
        ],
      ),
    );
  }
}
