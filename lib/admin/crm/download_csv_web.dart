import 'dart:convert';
import 'package:web/web.dart' as web;

bool downloadCsv(String filename, String csv) {
  final uri = Uri.dataFromString('\ufeff$csv',
      mimeType: 'text/csv', encoding: utf8, base64: true);
  final anchor = web.HTMLAnchorElement()
    ..href = uri.toString()
    ..download = filename;
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  return true;
}
