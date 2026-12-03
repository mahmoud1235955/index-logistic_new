import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

class PortSurface extends StatelessWidget {
  const PortSurface({
    super.key,
    required this.child,
    this.radius = BorderRadius.zero,
    this.alignment = Alignment.center,
    this.scrim,
    this.asset = 'assets/images/port-at-dusk.jpg',
  });

  final Widget child;
  final BorderRadius radius;
  final Alignment alignment;
  final Gradient? scrim;
  final String asset;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: radius,
    child: ColoredBox(
      color: AppTokens.navyDeep,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: Image.asset(
              asset,
              fit: BoxFit.cover,
              alignment: alignment,
              excludeFromSemantics: true,
            ),
          ),
          if (scrim != null)
            Positioned.fill(
              child: DecoratedBox(decoration: BoxDecoration(gradient: scrim)),
            ),
          child,
        ],
      ),
    ),
  );
}
