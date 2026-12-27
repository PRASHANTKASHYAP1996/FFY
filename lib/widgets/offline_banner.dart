import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import '../services/pending_call_ends.dart';

/// Shows a slim "No internet connection" bar above the app while the phone
/// cannot reach the network, and removes it as soon as the connection returns.
///
/// Reachability is checked with a DNS lookup of the Firestore host: on start,
/// every few seconds, and whenever the app comes back to the foreground. The
/// bar appears only after two failed checks in a row, so a brief blip does not
/// make it flash.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({
    super.key,
    required this.child,
    this.forceOffline = false,
  });

  final Widget child;

  /// Preview use only: draw the bar without checking the network.
  final bool forceOffline;

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner>
    with WidgetsBindingObserver {
  static const _host = 'firestore.googleapis.com';
  static const _interval = Duration(seconds: 8);
  static const _timeout = Duration(seconds: 4);

  Timer? _timer;
  int _failures = 0;
  late bool _offline = widget.forceOffline;
  bool _checking = false;

  // Widget tests have no network and must not leave timers running.
  bool get _enabled => !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(_interval, (_) => _check());
    _check();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_enabled) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    var reachable = false;
    try {
      final result = await InternetAddress.lookup(_host).timeout(_timeout);
      reachable = result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      reachable = false;
    }
    _checking = false;
    if (!mounted) return;

    _failures = reachable ? 0 : _failures + 1;
    final offline = _failures >= 2;
    if (offline == _offline) return;
    setState(() => _offline = offline);
    if (!offline) unawaited(PendingCallEnds.instance.retryNow());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: _offline
              ? Material(
                  color: AppPalette.textPrimary,
                  child: SafeArea(
                    bottom: false,
                    child: Semantics(
                      liveRegion: true,
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.wifi_off_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                            SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'No internet connection',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        Expanded(
          child: _offline
              // The bar already covers the status-bar inset.
              ? MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: widget.child,
                )
              : widget.child,
        ),
      ],
    );
  }
}
