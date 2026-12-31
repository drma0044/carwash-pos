import 'package:flutter/services.dart';

import 'formatters.dart';

/// يحول الأرقام العربية-الهندية إلى لاتينية ويقبل الأرقام فقط مع حد أقصى للطول.
class LatinDigitsFormatter extends TextInputFormatter {
  LatinDigitsFormatter({this.maxLength});

  final int? maxLength;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = Formatters.normalizeDigits(newValue.text).replaceAll(RegExp(r'\D'), '');
    if (maxLength != null && digits.length > maxLength!) digits = digits.substring(0, maxLength);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}

/// يقبل المبالغ العشرية (حتى 3 خانات) ويحول الأرقام العربية إلى لاتينية.
class AmountInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = Formatters.normalizeDigits(
      newValue.text,
    ).replaceAll('٫', '.').replaceAll(',', '.');
    if (text.isEmpty) return newValue.copyWith(text: '');
    if (!RegExp(r'^\d{0,6}(\.\d{0,3})?$').hasMatch(text)) return oldValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
