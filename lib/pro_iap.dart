// lib/pro_iap.dart
//
// ✅ Minimal, complete, working Pro IAP helper for a SINGLE monthly subscription.
// ✅ Persists "isPro" locally (SharedPreferences) so UI can unlock instantly on restart.
// ✅ Listens to purchase updates + restores purchases.
// ✅ Works for iOS + Android using the `in_app_purchase` plugin.
//
// IMPORTANT NOTES (read once):
// 1) This is a client-side entitlement check. For maximum security you would verify
//    receipts on a server, but for your current app (local-only data) this is a common start.
// 2) Your App Store Connect / Play Console Product ID MUST match `proMonthlyId` exactly.
// 3) Call `await ProIap.init();` once at app start (e.g., in initState).

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io' show Platform;



class ProIap {
  ProIap._(); // no instances

  /// ✅ CHANGE THIS ONLY if your product id changes in App Store Connect / Play Console
  static const String _iosProId = 'MyExpenseTrail_pro_monthly'; // Apple
  static const String _androidProId = 'MyExpenseTrail_pro'; // Google

  static String get proMonthlyId => Platform.isIOS ? _iosProId : _androidProId;

  static const String _isProKey = 'is_pro_user';

  static final InAppPurchase _iap = InAppPurchase.instance;

  static StreamSubscription<List<PurchaseDetails>>? _purchaseSub;

  static bool _isPro = false;

  /// Read-only (sync) getter for UI logic
  static bool get isPro => _isPro;

  /// Optional: handy for widgets that want to rebuild when Pro changes
  static final ValueNotifier<bool> proNotifier = ValueNotifier<bool>(false);

  /// Optional: cache the product so you can show price in UI if you want
  static ProductDetails? cachedProduct;

  static Future<void> _setPro(bool value) async {
    _isPro = value;
    proNotifier.value = value;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_isProKey, value);

    debugPrint('✅ Pro status set to: $value');
  }

  /// Call once at app start
  static Future<void> init() async {
    // 1) Load cached entitlement first (fast UI unlock)
    await _loadCachedIsPro();

    // 2) Check store availability
    final available = await _iap.isAvailable();
    debugPrint('IAP available: $available');

    if (!available) {
      debugPrint('IAP not available');
      return;
    }

    // 3) Listen for purchase updates (only set up once)
    _purchaseSub ??= _iap.purchaseStream.listen(
      (purchases) {
        _onPurchaseUpdated(purchases); // don't await here
      },
      onError: (e) {
        debugPrint('IAP stream error: $e');
      },
    );

    // 4) Fetch product details + restore (important for iOS)
    await _queryProduct();
    await restore();
  }

  // 🔔 Handles purchase updates from App Store / Play Store
  static void _onPurchaseUpdated(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      if (p.status == PurchaseStatus.purchased ||
          p.status == PurchaseStatus.restored) {
        // ✅ Unlock Pro
        await _setPro(true);

        // ✅ Finish the transaction (CRITICAL)
        if (p.pendingCompletePurchase) {
          await _iap.completePurchase(p);
        }
      } else if (p.status == PurchaseStatus.error) {
        debugPrint('IAP error: ${p.error}');
      }
    }
  }

  /// Call when app closes (optional)
  static Future<void> dispose() async {
    await _purchaseSub?.cancel();
    _purchaseSub = null;
  }

  /// Start purchase flow for the subscription
  static Future<void> buyPro() async {
    final available = await _iap.isAvailable();
    debugPrint('IAP available: $available');

    if (!available) return;

    if (cachedProduct == null) {
      debugPrint('Querying products...');
      await _queryProduct();
    }

    debugPrint('Cached product: ${cachedProduct?.id}');

    final product = cachedProduct;
    if (product == null) {
      debugPrint('❌ Product not found');
      return;
    }

    final purchaseParam = PurchaseParam(productDetails: product);
    debugPrint('🚀 Launching purchase sheet');
    await _iap.buyNonConsumable(purchaseParam: purchaseParam);
  }

  /// Restore purchases (use on app start and also add a "Restore" button for users)
  static Future<void> restore() async {
    try {
      await _iap.restorePurchases();
    } catch (_) {
      // ignore
    }
  }

  /// Manually lock pro (for debugging only)
  static Future<void> debugSetPro(bool v) async {
    await _saveIsPro(v);
  }

  // -------------------------
  // Internal helpers
  // -------------------------

  static Future<void> _queryProduct() async {
    final response = await _iap.queryProductDetails({proMonthlyId});
    if (response.productDetails.isNotEmpty) {
      cachedProduct = response.productDetails.first;
    }
  }

  static Future<void> _loadCachedIsPro() async {
    final prefs = await SharedPreferences.getInstance();
    _isPro = prefs.getBool(_isProKey) ?? false;
    proNotifier.value = _isPro;
  }

  static Future<void> _saveIsPro(bool v) async {
    _isPro = v;
    proNotifier.value = v;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_isProKey, v);
  }
}
