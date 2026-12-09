import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<void> savePrivatePdf(Future<Uint8List> Function() download) =>
    _save(download, false);
Future<void> savePrivateReceipt(Future<Uint8List> Function() download) =>
    _save(download, true);

Future<void> _save(Future<Uint8List> Function() download, bool receipt) =>
    saveCommunityFile(
      receipt ? 'index-payment-receipt.csv' : 'claim-evidence.pdf',
      receipt ? 'text/csv' : 'application/pdf',
      download,
    );

Future<void> saveCommunityFile(
  String name,
  String mime,
  Future<Uint8List> Function() download,
) async {
  final bytes = await download();
  try {
    final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
    final url = web.URL.createObjectURL(blob);
    final link = web.HTMLAnchorElement()
      ..href = url
      ..download = name;
    try {
      web.document.body?.append(link);
      link.click();
    } finally {
      link.remove();
      Future<void>.delayed(
        const Duration(seconds: 1),
        () => web.URL.revokeObjectURL(url),
      );
    }
  } finally {
    bytes.fillRange(0, bytes.length, 0);
  }
}
