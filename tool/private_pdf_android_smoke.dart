import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:index_logistic/features/claims/presentation/private_pdf_save.dart';

void main() => runApp(const MaterialApp(home: _PdfSmoke()));

class _PdfSmoke extends StatefulWidget {
  const _PdfSmoke();

  @override
  State<_PdfSmoke> createState() => _PdfSmokeState();
}

class _PdfSmokeState extends State<_PdfSmoke> {
  String status = 'Ready';

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(status),
          FilledButton(
            onPressed: () async {
              try {
                await savePrivatePdf(
                  () async => Uint8List.fromList(
                    ascii.encode('%PDF-1.7\nLocal export smoke fixture\n%%EOF'),
                  ),
                );
                if (mounted) setState(() => status = 'Picker returned');
              } catch (_) {
                if (mounted) setState(() => status = 'Export failed');
              }
            },
            child: const Text('Open PDF save picker'),
          ),
        ],
      ),
    ),
  );
}
