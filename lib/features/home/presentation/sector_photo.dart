import 'package:flutter/material.dart';

class SectorPhoto extends StatelessWidget {
  const SectorPhoto({super.key, required this.sectorId});

  final String sectorId;

  @override
  Widget build(BuildContext context) {
    const ids = {
      'SEC-01',
      'SEC-02',
      'SEC-03',
      'SEC-04',
      'SEC-05',
      'SEC-06',
      'SEC-07',
      'SEC-08',
    };
    return Image.asset(
      ids.contains(sectorId)
          ? 'assets/images/sectors/${sectorId.toLowerCase()}.jpg'
          : 'assets/images/port-at-dusk.jpg',
      fit: BoxFit.cover,
      width: double.infinity,
      excludeFromSemantics: true,
    );
  }
}
