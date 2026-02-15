import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'pro_limits.dart';

/// Your subscription product id (must match App Store Connect / Play Console)
const String kProMonthlyProductId = 'pro_monthly';

class PurchaseService {
  PurchaseService._internal();
  static final PurchaseService instance = PurchaseService._internal();

  final InAppPurchase _iap = InAppPurchase.instance;

  StreamSubscription<List<PurchaseDetails>>? _subscription;
  List<ProductDetails> _products = [];

  bool _isAvailable = false;
  bool get isAvailable => _isAvailable;

  List<ProductDetails> get products => _products;

  Future<void> initialize() async {
    _isAvailable = await _iap.isAvailable();

    if (!_isAvailable) {
      debugPrint('IAP not available');
      return;
    }

    _subscription = _iap.purchaseStream.listen(
      _onPurchaseUpdate,
      onDone: () => _subscription?.cancel(),
      onError: (error) => debugPrint('IAP Error: $error'),
    );

    await _loadProducts();
    await restorePurchases();
  }

  Future<void> _loadProducts() async {
    final response = await _iap.queryProductDetails({kProMonthlyProductId});

    if (response.error != null) {
      debugPrint('Error loading products: ${response.error}');
      return;
    }

    if (response.notFoundIDs.isNotEmpty) {
      debugPrint('Products not found: ${response.notFoundIDs}');
    }

    _products = response.productDetails;
    debugPrint('Loaded ${_products.length} products');
  }

  void _onPurchaseUpdate(List<PurchaseDetails> purchases) {
    for (final purchase in purchases) {
      _handlePurchase(purchase);
    }
  }

  Future<void> _handlePurchase(PurchaseDetails purchase) async {
    if (purchase.status == PurchaseStatus.purchased ||
        purchase.status == PurchaseStatus.restored) {
      if (purchase.productID == kProMonthlyProductId) {
        await ProLimits.setPro(true);
        debugPrint('✅ Pro unlocked');
      }
    }

    if (purchase.error != null) {
      debugPrint('Purchase error: ${purchase.error}');
    }

    if (purchase.pendingCompletePurchase) {
      await _iap.completePurchase(purchase);
    }
  }

  /// Buy Pro (monthly subscription)
  Future<bool> buyProMonthly() async {
    if (!_isAvailable) return false;

    final product =
        _products.where((p) => p.id == kProMonthlyProductId).toList();
    if (product.isEmpty) {
      debugPrint('Product not loaded/found');
      return false;
    }

    final purchaseParam = PurchaseParam(productDetails: product.first);

    try {
      return _iap.buyNonConsumable(purchaseParam: purchaseParam);
    } catch (e) {
      debugPrint('Purchase failed: $e');
      return false;
    }
  }

  Future<void> restorePurchases() async {
    if (!_isAvailable) return;
    await _iap.restorePurchases();
  }

  String get priceString {
    final p = _products.where((x) => x.id == kProMonthlyProductId).toList();
    if (p.isEmpty) return '£2.99';
    return p.first.price;
  }

  void dispose() {
    _subscription?.cancel();
  }
}
