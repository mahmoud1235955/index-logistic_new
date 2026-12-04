import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../domain/commercial_repository.dart';

class NativeStoreBilling {
  NativeStoreBilling(this.repository, this.organizationId);
  final CommercialRepository repository;
  final String organizationId;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  final _processing = <String>{};
  String? _accountToken;
  bool _disposed = false;

  static String? get platform => kIsWeb
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.android => 'google-play',
          TargetPlatform.iOS => 'app-store',
          _ => null,
        };

  Future<ProductDetails?> prepare(VoidCallback updated) async {
    final store = platform;
    if (store == null) return null;
    final offer = await repository.read(
      'billing/native/$store?organization=$organizationId',
    );
    if (offer['enabled'] != true ||
        offer['productId'] is! String ||
        offer['accountToken'] is! String ||
        !await InAppPurchase.instance.isAvailable()) {
      return null;
    }
    final id = offer['productId'] as String;
    final products = await InAppPurchase.instance.queryProductDetails({id});
    if (_disposed ||
        products.productDetails.length != 1 ||
        products.productDetails.single.id != id) {
      return null;
    }
    await _subscription?.cancel();
    if (_disposed) return null;
    _accountToken = offer['accountToken'] as String;
    _subscription = InAppPurchase.instance.purchaseStream.listen((purchases) {
      for (final purchase in purchases.where(
        (purchase) => purchase.productID == id,
      )) {
        unawaited(
          _verify(
            store,
            purchase,
          ).then((_) => updated()).catchError((Object _) => updated()),
        );
      }
    });
    return products.productDetails.single;
  }

  Future<bool> purchase(ProductDetails product) =>
      InAppPurchase.instance.buyNonConsumable(
        purchaseParam: PurchaseParam(
          productDetails: product,
          applicationUserName: _accountToken,
        ),
      );

  Future<void> restore() => InAppPurchase.instance.restorePurchases(
    applicationUserName: _accountToken,
  );

  Future<void> _verify(String store, PurchaseDetails purchase) async {
    if (purchase.status != PurchaseStatus.purchased &&
        purchase.status != PurchaseStatus.restored) {
      return;
    }
    final evidence = purchase.verificationData.serverVerificationData;
    if (evidence.isEmpty || !_processing.add(evidence)) return;
    try {
      final result = await repository
          .write('POST', 'billing/native/$store/verify', {
            'organizationId': organizationId,
            'productId': purchase.productID,
            'evidence': evidence,
          });
      if (result['verified'] == true && purchase.pendingCompletePurchase) {
        await InAppPurchase.instance.completePurchase(purchase);
      }
    } finally {
      _processing.remove(evidence);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await _subscription?.cancel();
  }
}
