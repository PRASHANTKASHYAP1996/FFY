import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'app_log.dart';

/// What happened to a Google Play top-up, for the wallet screen to show.
class PlayTopupEvent {
  const PlayTopupEvent({required this.ok, required this.message});
  final bool ok;
  final String message;
}

/// Adds money to the wallet through Google Play billing.
///
/// Each pack is a consumable product in Play Console. After Google Play says
/// the payment went through, the server checks it with Google and adds the
/// credits once. Only then is the purchase consumed, so a payment is never
/// lost if the app closes halfway: it is retried on the next start.
class PlayBillingService {
  PlayBillingService._();
  static final PlayBillingService instance = PlayBillingService._();

  /// Rupees added to the wallet -> Play Console product id.
  static const Map<int, String> packProductIds = {
    99: 'credits_99',
    199: 'credits_199',
    499: 'credits_499',
    999: 'credits_999',
  };
  static const List<int> packAmounts = [99, 199, 499, 999];

  final _events = StreamController<PlayTopupEvent>.broadcast();
  Stream<PlayTopupEvent> get events => _events.stream;

  StreamSubscription<List<PurchaseDetails>>? _sub;
  final Set<String> _inFlight = <String>{};

  /// Starts listening for purchases. Safe to call more than once.
  void start() {
    if (_sub != null ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _sub = InAppPurchase.instance.purchaseStream.listen(
      _onPurchases,
      onError: (Object e) => AppLog.debug('play_billing.stream_error $e'),
    );
  }

  /// Picks up purchases that were paid but not yet added to the wallet.
  Future<void> resumeUnfinished() async {
    start();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (_sub == null || uid == null) return;
    try {
      await InAppPurchase.instance.restorePurchases(applicationUserName: uid);
    } catch (e) {
      AppLog.debug('play_billing.restore_failed $e');
    }
  }

  /// Opens Google Play's payment sheet. Returns an error message to show,
  /// or null when the sheet opened.
  Future<String?> buy(int amount) async {
    start();
    final productId = packProductIds[amount];
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (productId == null || uid == null || _sub == null) {
      return "Adding money isn't available right now.";
    }
    final store = InAppPurchase.instance;
    if (!await store.isAvailable()) {
      return "Google Play isn't available on this phone right now.";
    }
    final response = await store.queryProductDetails({productId});
    if (response.productDetails.isEmpty) {
      return "Adding money isn't ready yet. Try again later.";
    }
    final ok = await store.buyConsumable(
      purchaseParam: PurchaseParam(
        productDetails: response.productDetails.first,
        applicationUserName: uid,
      ),
      autoConsume: false,
    );
    return ok ? null : "Couldn't open Google Play. Try again.";
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          _events.add(const PlayTopupEvent(
            ok: true,
            message: 'Payment pending. Your wallet updates once it completes.',
          ));
        case PurchaseStatus.canceled:
          break;
        case PurchaseStatus.error:
          _events.add(const PlayTopupEvent(
            ok: false,
            message: "Payment didn't go through. You weren't charged.",
          ));
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          await _deliver(purchase);
      }
    }
  }

  Future<void> _deliver(PurchaseDetails purchase) async {
    final token = purchase.verificationData.serverVerificationData;
    if (token.isEmpty || !_inFlight.add(token)) return;
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('verifyPlayPurchase_v1')
          .call<Map<String, dynamic>>({
        'productId': purchase.productID,
        'purchaseToken': token,
      });
      final data = result.data;
      if (data['ok'] != true) return;
      final addition = InAppPurchase.instance
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      await addition.consumePurchase(purchase);
      if (data['alreadyCredited'] != true) {
        final credits = data['credits'];
        _events.add(PlayTopupEvent(
          ok: true,
          message: '₹$credits added to your wallet',
        ));
      }
    } on FirebaseFunctionsException catch (e) {
      AppLog.debug('play_billing.verify_failed ${e.code}');
      _events.add(PlayTopupEvent(
        ok: false,
        message: e.code == 'failed-precondition' && (e.message ?? '').isNotEmpty
            ? e.message!
            : "Payment received, but the wallet didn't update yet. "
                "It'll retry next time you open the app.",
      ));
    } catch (e) {
      AppLog.debug('play_billing.verify_failed $e');
    } finally {
      _inFlight.remove(token);
    }
  }
}
