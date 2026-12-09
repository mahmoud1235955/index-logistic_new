import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

Future<void> savePrivatePdf(Future<Uint8List> Function() download) =>
    _save(download, false);
Future<void> savePrivateReceipt(Future<Uint8List> Function() download) =>
    _save(download, true);

Future<void> _save(Future<Uint8List> Function() download, bool receipt) async {
  final name = receipt ? 'index-payment-receipt.csv' : 'claim-evidence.pdf';
  if ({
    TargetPlatform.android,
    TargetPlatform.iOS,
  }.contains(defaultTargetPlatform)) {
    final bytes = await download();
    try {
      await const MethodChannel(
        'index_logistics/private_pdf',
      ).invokeMethod<bool>(receipt ? 'saveReceipt' : 'save', bytes);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
    return;
  }
  final destination = await getSaveLocation(suggestedName: name);
  if (destination == null) return;
  final bytes = await download();
  try {
    await XFile.fromData(
      bytes,
      mimeType: receipt ? 'text/csv' : 'application/pdf',
    ).saveTo(destination.path);
  } finally {
    bytes.fillRange(0, bytes.length, 0);
  }
}

Future<void> saveCommunityFile(
  String name,
  String mime,
  Future<Uint8List> Function() download,
) async {
  if ({
    TargetPlatform.android,
    TargetPlatform.iOS,
  }.contains(defaultTargetPlatform)) {
    final bytes = await download();
    try {
      await const MethodChannel(
        'index_logistics/private_pdf',
      ).invokeMethod<bool>('saveAttachment', {
        'name': name,
        'mime': mime,
        'bytes': bytes,
      });
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
    return;
  }
  final destination = await getSaveLocation(suggestedName: name);
  if (destination == null) return;
  final bytes = await download();
  try {
    await XFile.fromData(bytes, mimeType: mime).saveTo(destination.path);
  } finally {
    bytes.fillRange(0, bytes.length, 0);
  }
}
