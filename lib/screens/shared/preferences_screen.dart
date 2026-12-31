import 'package:flutter/material.dart';

import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../services/firestore_service.dart';
import '../admin/settings_tab.dart';

/// إعدادات الموظف: اللغة والمظهر فقط — باقي الإعدادات للأدمن.
class PreferencesScreen extends StatelessWidget {
  const PreferencesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('الإعدادات', 'Settings'))),
      body: PullToRefresh(
        onRefresh: FirestoreService.instance.refreshSettings,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            MaxWidth(
              maxWidth: 640,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppPreferencesCard(),
                  const SizedBox(height: 14),
                  const TaxSettingsCard(),
                  const SizedBox(height: 14),
                  const DiscountSettingsCard(),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Icon(Icons.lock_outline, size: 18, color: AppColors.textMuted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr(
                            'باقي الإعدادات (الخدمات، الأسعار، المستخدمون، سلة المحذوفات) متاحة للأدمن فقط.',
                            'Other settings (services, prices, users, recycle bin) are available to the admin only.',
                          ),
                          style: TextStyle(color: AppColors.textMuted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
