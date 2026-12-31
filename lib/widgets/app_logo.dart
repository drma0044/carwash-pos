import 'package:flutter/material.dart';

import '../core/app_constants.dart';
import '../core/app_theme.dart';

/// شعار المغسلة من `assets/images/logo.png` مع بديل في حال عدم وجود الملف.
///
/// [size] هو الارتفاع الأقصى: الشعار العريض (مثل شعار السيارة الحالي) يأخذ عرضاً
/// حتى 2.6 × [size]، والشعار المربع يبقى مربعاً — فيعمل أي شعار تضعه دون تعديل الكود.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 96});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: size * 2.6, maxHeight: size),
      child: Image.asset(
        BusinessInfo.logoAsset,
        fit: BoxFit.contain,
        // الشعار أحادي اللون بخلفية شفافة: يُلوَّن بالأصفر الذهبي حسب المظهر
        color: AppColors.logo,
        colorBlendMode: BlendMode.srcIn,
        errorBuilder: (_, _, _) => SizedBox(
          width: size,
          height: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.surfaceHigh,
              border: Border.all(color: AppColors.gold, width: 2),
            ),
            child: Icon(Icons.local_car_wash, color: AppColors.gold, size: size * 0.5),
          ),
        ),
      ),
    );
  }
}
