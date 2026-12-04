import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../core/localization/app_copy.dart';
import '../../journeys/presentation/workspace_widgets.dart';
import '../data/native_store_billing.dart';
import '../domain/commercial_repository.dart';

class NativeStorePanel extends StatefulWidget {
  const NativeStorePanel({
    super.key,
    required this.copy,
    required this.organization,
  });
  final AppCopy copy;
  final String organization;

  @override
  State<NativeStorePanel> createState() => _NativeStorePanelState();
}

class _NativeStorePanelState extends State<NativeStorePanel> {
  late final _billing = NativeStoreBilling(
    context.read<CommercialRepository>(),
    widget.organization,
  );
  ProductDetails? _product;

  @override
  void initState() {
    super.initState();
    if (NativeStoreBilling.platform != null) {
      _billing
          .prepare(() {})
          .then((product) {
            if (mounted) setState(() => _product = product);
          })
          .catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    if (NativeStoreBilling.platform != null) _billing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    if (product == null) return const SizedBox.shrink();
    return Wrap(
      spacing: 12,
      children: [
        FilledButton(
          onPressed: () => _billing.purchase(product),
          child: Text(product.price),
        ),
        TextButton(
          onPressed: _billing.restore,
          child: Text(
            widget.copy.local('Restore purchases', 'استعادة المشتريات'),
          ),
        ),
      ],
    );
  }
}
