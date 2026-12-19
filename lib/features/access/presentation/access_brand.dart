import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';

class AccessBrand extends StatelessWidget {
  const AccessBrand({super.key, this.inverse = false, this.compact = false});
  final bool inverse;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = AppTokens.of(context);
    final foreground = inverse ? AppTokens.white : palette.navy;
    return Semantics(
      label: 'Index Logistics',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 38 : 48,
            height: compact ? 38 : 48,
            decoration: BoxDecoration(
              color: inverse
                  ? AppTokens.white.withValues(alpha: .12)
                  : AppTokens.navy,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.local_shipping_outlined,
              color: AppTokens.white,
              size: compact ? 21 : 26,
            ),
          ),
          const SizedBox(width: 12),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'INDEX',
                style: TextStyle(
                  color: foreground,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  fontSize: compact ? 14 : 17,
                ),
              ),
              Text(
                'LOGISTICS',
                style: TextStyle(
                  color: inverse ? AppTokens.gold : palette.green,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                  fontSize: compact ? 9 : 10,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
