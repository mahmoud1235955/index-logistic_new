import 'package:web/web.dart' as web;

void openCheckout(Uri uri) {
  if (uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      !const {
        'accept.paymob.com',
        'oman.paymob.com',
        'ksa.paymob.com',
        'uae.paymob.com',
      }.contains(uri.host) ||
      uri.path != '/unifiedcheckout/') {
    throw const FormatException('Unexpected checkout URL');
  }
  web.window.open(uri.toString(), '_blank', 'noopener,noreferrer');
}
