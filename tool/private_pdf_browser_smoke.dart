import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:index_logistic/features/claims/presentation/private_pdf_save_web.dart';
import 'package:web/web.dart' as web;

Future<void> main() async {
  try {
    await _verifyExport();
    web.document.body!.textContent = 'PDF_SMOKE_PASS';
  } catch (error) {
    web.document.body!.textContent = 'PDF_SMOKE_FAIL $error';
  }
}

Future<void> _verifyExport() async {
  final fixture = ascii.encode('%PDF-1.7\nLocal export smoke fixture\n%%EOF');
  final bytes = Uint8List.fromList(fixture);
  final clicked = Completer<String>();
  final listener = ((web.Event event) {
    final target = event.target;
    if (target == null || !target.isA<web.HTMLAnchorElement>()) return;
    final link = target as web.HTMLAnchorElement;
    if (link.download != 'claim-evidence.pdf') return;
    // Inspect the generated download without writing a copy to disk.
    event.preventDefault();
    clicked.complete(link.href);
  }).toJS;
  web.document.addEventListener('click', listener);
  try {
    await savePrivatePdf(() async => bytes);
    final url = await clicked.future.timeout(const Duration(seconds: 5));
    if (!url.startsWith('blob:') || bytes.any((value) => value != 0)) {
      throw StateError('Expected a temporary URL and a cleared source buffer');
    }
    final response = await web.window.fetch(url.toJS).toDart;
    final exported = (await response.arrayBuffer().toDart).toDart.asUint8List();
    if (response.headers.get('content-type') != 'application/pdf' ||
        base64Encode(exported) != base64Encode(fixture)) {
      throw StateError('Unexpected PDF media type or bytes');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    try {
      await web.window.fetch(url.toJS).toDart;
    } catch (_) {
      return;
    }
    throw StateError('Expected the temporary URL to be revoked');
  } finally {
    web.document.removeEventListener('click', listener);
  }
}
