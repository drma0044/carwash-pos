import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'whatsapp_sender.dart';

/// تصدير البيانات كملف CSV (UTF-8 مع BOM ليظهر النص العربي بشكل صحيح في Excel)
/// ثم مشاركته عبر قائمة المشاركة في أندرويد (Drive، واتساب، البريد...).
class CsvExporter {
  CsvExporter._();

  static const String _bom = '\uFEFF';

  static String toCsv(List<List<Object?>> rows) {
    final buffer = StringBuffer(_bom);
    for (final row in rows) {
      buffer.write(row.map(_escape).join(','));
      buffer.write('\r\n');
    }
    return buffer.toString();
  }

  static String _escape(Object? value) {
    var text = value?.toString() ?? '';
    // منع حقن الصيغ في Excel (CSV Injection)
    if (text.isNotEmpty && '=+-@'.contains(text[0])) text = "'$text";
    final needsQuotes =
        text.contains(',') || text.contains('"') || text.contains('\n') || text.contains('\r');
    if (needsQuotes) text = '"${text.replaceAll('"', '""')}"';
    return text;
  }

  static Future<void> share({
    required String fileName,
    required List<List<Object?>> rows,
    String? subject,
  }) async {
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/$fileName');
    // بايتات UTF-8 BOM (EF BB BF) في بداية الملف ليقرأ Excel العربية بشكل صحيح
    final body = utf8.encode(toCsv(rows).substring(_bom.length));
    await file.writeAsBytes([0xEF, 0xBB, 0xBF, ...body], flush: true);
    final shared = await WhatsAppSender.instance.shareFile(
      filePath: file.path,
      mimeType: 'text/csv',
      title: subject ?? fileName,
    );
    if (shared) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv', name: fileName)],
        subject: subject,
        title: subject,
      ),
    );
  }
}
