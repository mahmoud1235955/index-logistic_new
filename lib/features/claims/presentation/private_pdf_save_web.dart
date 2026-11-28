import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<void> savePrivatePdf(Future<Uint8List> Function() download) async {
  final bytes = await download();
  try {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'application/pdf'),
    );
    final url = web.URL.createObjectURL(blob);
    final link = web.HTMLAnchorElement()
      ..href = url
      ..download = 'claim-evidence.pdf';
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
