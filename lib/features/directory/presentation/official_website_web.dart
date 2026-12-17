import 'package:web/web.dart' as web;

const canOpenOfficialWebsite = true;

void openOfficialWebsite(Uri website) {
  web.window.open(website.toString(), '_blank', 'noopener,noreferrer');
}
