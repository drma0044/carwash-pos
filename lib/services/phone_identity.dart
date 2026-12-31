import 'package:flutter/services.dart';

import '../core/app_exception.dart';
import '../core/app_settings.dart';
import '../models/staff_phone_model.dart';

/// هوية هذا الهاتف من أندرويد، لربط رمز العامل بهاتف واحد.
class PhoneIdentity {
  PhoneIdentity._();

  static const _channel = MethodChannel('com.example.carwash/device');
  static PhoneInfo? _cached;

  static Future<PhoneInfo> load() async {
    if (_cached != null) return _cached!;
    final data = await _channel.invokeMapMethod<String, String>('info');
    final id = (data?['id'] ?? '').toLowerCase();
    if (id.isEmpty) {
      throw AppException(
        tr('تعذر التعرف على هذا الهاتف. راجع الإدارة.', 'This phone could not be identified.'),
      );
    }
    return _cached = PhoneInfo(
      id: id,
      model: data?['model'] ?? 'Android',
      os: data?['os'] ?? 'Android',
    );
  }
}
