import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// تحديث يدوي: يقرأ من خادم Firebase مباشرة، لا من النسخة المحفوظة في الجهاز.
/// ما يصل من الخادم يظهر تلقائياً في القوائم المفتوحة لأنها تستمع لنفس البيانات.
class ServerRefresh {
  ServerRefresh._();

  static const _server = GetOptions(source: Source.server);

  /// [sources]: استعلامات أو مستندات Firestore المعروضة في الشاشة.
  static Future<void> run(List<Object> sources) => attempt(
    fetch: () => Future.wait<Object?>([
      for (final source in sources)
        if (source is Query<Map<String, dynamic>>)
          source.get(_server)
        else
          (source as DocumentReference<Map<String, dynamic>>).get(_server),
    ]),
    reconnect: _reconnect,
  );

  /// مع الإنترنت الضعيف قد يبقى اتصال Firestore معلّقاً دون أن ينقطع، فلا تصل التغييرات.
  /// إذا لم يرد الخادم نعيد فتح الاتصال ثم نحاول مرة واحدة أخرى.
  @visibleForTesting
  static Future<void> attempt({
    required Future<Object?> Function() fetch,
    required Future<void> Function() reconnect,
    Duration patience = const Duration(seconds: 8),
  }) async {
    try {
      await fetch().timeout(patience);
      return;
    } on TimeoutException {
      // نعيد الوصل ونحاول
    } on FirebaseException catch (e) {
      if (e.code != 'unavailable' && e.code != 'deadline-exceeded') rethrow;
    }
    await reconnect();
    await fetch().timeout(patience * 2);
  }

  static Future<void>? _reconnecting;

  static Future<void> _reconnect() => _reconnecting ??= () async {
    final db = FirebaseFirestore.instance;
    try {
      await db.disableNetwork();
    } finally {
      await db.enableNetwork();
      _reconnecting = null;
    }
  }();
}
