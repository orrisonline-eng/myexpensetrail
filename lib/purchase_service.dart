import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'pro_limits.dart';

/// Must exactly match the Product ID in App Store Connect and Google Play.
const String kProMonthlyProductId = 'pro_monthly';

class PurchaseService {
  PurchaseService._internal();

  static final PurchaseService instance = PurchaseService._internal();

  final InAppPurchase _iap = InAppPurchase.instance;

  StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;

  List<ProductDetails> _products = <ProductDetails>[];

  bool _isAvailable = false;
  bool _initialized = false;
  bool _isLoadingProducts = false;
  String? _lastError;

  bool get isAvailable => _isAvailable;

  bool get isInitialized => _initialized;

  bool get isLoadingProducts => _isLoadingProducts;

  String? get lastError => _lastError;

  List<ProductDetails> get products =>
      List<ProductDetails>.unmodifiable(_products);

  ProductDetails? get proMonthlyProduct {
    for (final product in _products) {
      if (product.id == kProMonthlyProductId) {
        return product;
      }
    }

    return null;
  }

  /// Initializes StoreKit / Google Play Billing.
  ///
  /// Safe to call more than once.
  Future<void> initialize() async {
    if (_initialized) {
      return;
    }

    _lastError = null;

    try {
      _isAvailable = await _iap.isAvailable();

      if (!_isAvailable) {
        _lastError = 'The app store is currently unavailable.';
        debugPrint('IAP unavailable');
        return;
      }

      _purchaseSubscription = _iap.purchaseStream.listen(
        _onPurchaseUpdate,
        onError: (Object error, StackTrace stackTrace) {
          _lastError = error.toString();

          debugPrint('IAP stream error: $error');
          debugPrintStack(stackTrace: stackTrace);
        },
        onDone: () {
          _purchaseSubscription?.cancel();
          _purchaseSubscription = null;
        },
      );

      await loadProducts();

      _initialized = true;

      // Restore previous purchases after the listener is active.
      await restorePurchases();
    } catch (error, stackTrace) {
      _lastError = error.toString();

      debugPrint('IAP initialization failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// Loads the subscription product from the current store.
  Future<bool> loadProducts() async {
    if (_isLoadingProducts) {
      return false;
    }

    if (!_isAvailable) {
      _lastError = 'The app store is currently unavailable.';
      return false;
    }

    _isLoadingProducts = true;
    _lastError = null;

    try {
      final ProductDetailsResponse response = await _iap.queryProductDetails(
        <String>{kProMonthlyProductId},
      );

      debugPrint('Store response error: ${response.error}');
      debugPrint('Not found IDs: ${response.notFoundIDs}');
      debugPrint(
        'Products returned: ${response.productDetails.length}',
      );

      for (final product in response.productDetails) {
        debugPrint(
          'Product: ${product.id} | ${product.title} | ${product.price}',
        );
      }

      if (response.error != null) {
        _products = <ProductDetails>[];
        _lastError = '${response.error!.code}: ${response.error!.message}';

        debugPrint('Product query error: $_lastError');
        return false;
      }

      if (response.notFoundIDs.isNotEmpty) {
        _products = response.productDetails;
        _lastError = 'Product not found: ${response.notFoundIDs.join(', ')}';

        debugPrint(_lastError);
        return false;
      }

      _products = response.productDetails;

      final ProductDetails? product = proMonthlyProduct;

      if (product == null) {
        _lastError = 'The subscription product could not be loaded.';
        debugPrint(_lastError);
        return false;
      }

      debugPrint(
        'Loaded subscription: '
        '${product.id}, ${product.title}, ${product.price}',
      );

      return true;
    } catch (error, stackTrace) {
      _products = <ProductDetails>[];
      _lastError = error.toString();

      debugPrint('Product loading failed: $error');
      debugPrintStack(stackTrace: stackTrace);

      return false;
    } finally {
      _isLoadingProducts = false;
    }
  }

  void _onPurchaseUpdate(List<PurchaseDetails> purchases) {
    for (final purchase in purchases) {
      unawaited(_handlePurchase(purchase));
    }
  }

  Future<void> _handlePurchase(
    PurchaseDetails purchase,
  ) async {
    try {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          debugPrint(
            'Purchase pending: ${purchase.productID}',
          );
          break;

        case PurchaseStatus.purchased:
          await _activatePurchase(purchase);
          break;

        case PurchaseStatus.restored:
          await _activatePurchase(purchase);
          break;

        case PurchaseStatus.error:
          _lastError =
              purchase.error?.message ?? 'The purchase could not be completed.';

          debugPrint(
            'Purchase error: '
            '${purchase.error?.code} - '
            '${purchase.error?.message}',
          );
          break;

        case PurchaseStatus.canceled:
          debugPrint(
            'Purchase canceled: ${purchase.productID}',
          );
          break;
      }
    } catch (error, stackTrace) {
      _lastError = error.toString();

      debugPrint('Purchase handling failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      if (purchase.pendingCompletePurchase) {
        try {
          await _iap.completePurchase(purchase);
        } catch (error, stackTrace) {
          _lastError = error.toString();

          debugPrint(
            'Completing purchase failed: $error',
          );
          debugPrintStack(stackTrace: stackTrace);
        }
      }
    }
  }

  Future<void> _activatePurchase(
    PurchaseDetails purchase,
  ) async {
    if (purchase.productID != kProMonthlyProductId) {
      debugPrint(
        'Ignoring unknown purchase: ${purchase.productID}',
      );
      return;
    }

    /*
      For a production app, validate the receipt with your own
      server before granting permanent access.

      This keeps the same local entitlement approach used by
      your existing app.
    */
    await ProLimits.setPro(true);

    _lastError = null;

    debugPrint(
      'Pro activated from ${purchase.status.name}: '
      '${purchase.productID}',
    );
  }

  /// Starts the monthly subscription purchase.
  ///
  /// A `true` result means the store purchase flow was launched.
  /// The final purchase result arrives later through purchaseStream.
  Future<bool> buyProMonthly() async {
    _lastError = null;

    if (!_initialized) {
      await initialize();
    }

    if (!_isAvailable) {
      _lastError = 'The app store is currently unavailable.';
      return false;
    }

    ProductDetails? product = proMonthlyProduct;

    if (product == null) {
      final bool loaded = await loadProducts();

      if (!loaded) {
        return false;
      }

      product = proMonthlyProduct;
    }

    if (product == null) {
      _lastError = 'The monthly subscription is currently unavailable.';
      return false;
    }

    try {
      final PurchaseParam purchaseParam = PurchaseParam(
        productDetails: product,
      );

      /*
        Flutter's in_app_purchase package uses
        buyNonConsumable for auto-renewable subscriptions.
      */
      final bool started = await _iap.buyNonConsumable(
        purchaseParam: purchaseParam,
      );

      if (!started) {
        _lastError = 'The purchase could not be started. Please try again.';
      }

      return started;
    } catch (error, stackTrace) {
      _lastError = error.toString();

      debugPrint('Purchase launch failed: $error');
      debugPrintStack(stackTrace: stackTrace);

      return false;
    }
  }

  /// Compatibility alias if main.dart currently calls buyPro().
  Future<bool> buyPro() {
    return buyProMonthly();
  }

  Future<void> restorePurchases() async {
    _lastError = null;

    if (!_initialized && !_isAvailable) {
      await initialize();
      return;
    }

    if (!_isAvailable) {
      _lastError = 'The app store is currently unavailable.';
      return;
    }

    try {
      await _iap.restorePurchases();
    } catch (error, stackTrace) {
      _lastError = error.toString();

      debugPrint('Restore purchases failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  String get priceString {
    return proMonthlyProduct?.price ?? '£2.99';
  }

  Future<void> dispose() async {
    await _purchaseSubscription?.cancel();
    _purchaseSubscription = null;
    _initialized = false;
  }
}
