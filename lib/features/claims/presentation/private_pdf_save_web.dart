import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<void> savePrivatePdf(Future<Uint8List> Function() download) =>
    _save(download, false);
Future<void> savePrivateReceipt(Future<Uint8List> Function() download) =>
    _save(download, true);

Future<void> _save(Future<Uint8List> Function() download, bool receipt) async {
  final bytes = await download();
  try {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: receipt ? 'text/csv' : 'application/pdf'),
    );
    final url = web.URL.createObjectURL(blob);
    final link = web.HTMLAnchorElement()
      ..href = url
      ..download = receipt ? 'index-payment-receipt.csv' : 'claim-evidence.pdf';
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
