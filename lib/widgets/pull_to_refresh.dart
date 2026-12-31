import 'package:flutter/material.dart';

import '../core/app_exception.dart';
import '../core/app_theme.dart';
import 'dialogs.dart';

/// السحب للأسفل لتحديث البيانات. يعمل أيضاً مع القوائم القصيرة والفارغة.
/// عند الفشل تبقى البيانات المعروضة كما هي وتظهر رسالة بالسبب.
class PullToRefresh extends StatelessWidget {
  const PullToRefresh({super.key, required this.onRefresh, required this.child});

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: AppColors.emerald,
    backgroundColor: AppColors.surfaceHigh,
    onRefresh: () async {
      try {
        await onRefresh();
      } catch (e) {
        if (context.mounted) showAppSnack(context, describeError(e), type: SnackType.error);
      }
    },
    child: Builder(
      builder: (context) {
        final behavior = ScrollConfiguration.of(context);
        return ScrollConfiguration(
          // نضيف السحب إلى سلوك المنصة ولا نستبدله، وإلا بقيت القائمة منزاحة بعد الإفلات
          behavior: behavior.copyWith(
            physics: AlwaysScrollableScrollPhysics(parent: behavior.getScrollPhysics(context)),
          ),
          child: child,
        );
      },
    ),
  );
}
