import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

bool supportsBrowserSession(Uri api) =>
    web.window.isSecureContext &&
    (Uri.base.scheme == 'https' || Uri.base.scheme == 'http') &&
    Uri.base.resolveUri(api).origin == Uri.base.origin &&
    (web.window.navigator as JSObject).getProperty<JSAny?>('locks'.toJS) !=
        null;

Future<T> lockBrowserSession<T>(Future<T> Function() action) async {
  late T result;
  Object? error;
  StackTrace? trace;
  Future<JSAny?> run() async {
    try {
      result = await action();
    } catch (caught, stack) {
      error = caught;
      trace = stack;
    }
    return null;
  }

  await web.window.navigator.locks
      .request('index-logistics-browser-session', ((JSAny? _) => run().toJS).toJS)
      .toDart;
  if (error case final failure?) Error.throwWithStackTrace(failure, trace!);
  return result;
}
