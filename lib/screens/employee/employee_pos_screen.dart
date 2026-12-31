import 'package:flutter/material.dart';

import '../../core/app_settings.dart';
import '../../core/app_constants.dart';
import '../../core/app_theme.dart';
import '../../models/user_model.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/dynamic_qr_dialog.dart';
import '../../widgets/staff_notifications.dart';
import '../shared/session_guard.dart';
import '../../services/whatsapp_sender.dart';
import '../shared/preferences_screen.dart';
import 'open_orders_tab.dart';
import 'completed_orders_tab.dart';

/// واجهة الموظف (نقطة البيع) — مقيدة بفرع واحد فقط.
///
/// تعمل على فرع الجهاز المختار من الإعدادات (يمكن للكاشير والأدمن تغييره).
/// للأدمن يظهر زر الرجوع للوحة التحكم بدلاً من تسجيل الخروج.
class EmployeePosScreen extends StatefulWidget {
  const EmployeePosScreen({super.key, required this.user, required this.branchId});

  final UserModel user;
  final String branchId;

  @override
  State<EmployeePosScreen> createState() => _EmployeePosScreenState();
}

class _EmployeePosScreenState extends State<EmployeePosScreen> {
  late final SessionGuard _guard;

  @override
  void initState() {
    super.initState();
    _guard = SessionGuard(
      user: widget.user,
      onInvalid: (message) {
        if (mounted) logoutToPinScreen(context, message: message);
      },
    )..start();
  }

  @override
  void dispose() {
    _guard.dispose();
    super.dispose();
  }

  Future<void> _confirmLogout() async {
    final confirmed = await confirmDialog(
      context,
      title: tr('تسجيل الخروج', 'Log out'),
      message: tr(
        'هل تريد تسجيل الخروج والعودة لشاشة رمز الدخول؟',
        'Log out and return to the PIN screen?',
      ),
      confirmText: tr('تسجيل الخروج', 'Log out'),
    );
    if (confirmed && mounted) logoutToPinScreen(context);
  }

  @override
  Widget build(BuildContext context) {
    // فرع الجهاز من الإعدادات (يتغير فوراً عند تعديله)، وإلا الفرع المُمرر
    final branchId = Branch.tryParse(AppSettings.instance.branchId)?.id ?? widget.branchId;
    final branchName = Branch.displayName(branchId);
    final isAdminSession = widget.user.isAdmin;

    final screen = PopScope(
      // الموظف لا يخرج بزر الرجوع؛ يجب تأكيد تسجيل الخروج.
      canPop: isAdminSession,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLogout();
      },
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            titleSpacing: isAdminSession ? 0 : 14,
            title: Row(
              children: [
                const AppLogo(size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.user.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                      Row(
                        children: [
                          Icon(Icons.storefront, size: 15, color: AppColors.gold),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              isAdminSession
                                  ? tr('$branchName (وضع الأدمن)', '$branchName (admin mode)')
                                  : branchName,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, color: AppColors.gold),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              // الباركود المتغير: متاح دائماً للموظف والأدمن
              DynamicQrButton(user: widget.user),
              // زر سريع لاختيار نسخة واتساب التي تُرسل منها الفواتير في هذا الجهاز
              PopupMenuButton<WhatsAppApp>(
                key: const ValueKey('quick_whatsapp_selector'),
                tooltip: tr('نسخة واتساب', 'WhatsApp app'),
                icon: Badge(
                  label: Text(
                    WhatsAppApp.fromPackage(AppSettings.instance.whatsappPackage) ==
                            WhatsAppApp.business
                        ? 'B'
                        : 'W',
                  ),
                  backgroundColor: AppColors.emerald,
                  child: Icon(Icons.chat_outlined, color: AppColors.emerald),
                ),
                onSelected: (app) async {
                  await AppSettings.instance.saveWhatsAppPackage(app.packageName);
                  if (context.mounted) {
                    showAppSnack(
                      context,
                      tr(
                        'الفواتير تُرسل الآن عبر ${app.label}',
                        'Invoices now open in ${app.label}',
                      ),
                      type: SnackType.success,
                    );
                  }
                },
                itemBuilder: (_) => [
                  for (final app in WhatsAppApp.values)
                    CheckedPopupMenuItem(
                      value: app,
                      checked: AppSettings.instance.whatsappPackage == app.packageName,
                      child: Text(app.label),
                    ),
                ],
              ),
              IconButton(
                tooltip: tr('الإعدادات', 'Settings'),
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => const PreferencesScreen())),
                icon: const Icon(Icons.settings_outlined),
              ),
              // تسجيل الخروج متاح دائماً (للموظف وللأدمن داخل الكاشير)
              IconButton(
                tooltip: tr('تسجيل الخروج', 'Log out'),
                onPressed: _confirmLogout,
                icon: Icon(Icons.logout, color: AppColors.danger),
              ),
              const SizedBox(width: 4),
            ],
            bottom: TabBar(
              tabs: [
                Tab(
                  icon: const Icon(Icons.pending_actions),
                  text: tr('الطلبات النشطة', 'Active orders'),
                ),
                Tab(
                  icon: const Icon(Icons.receipt_long),
                  text: tr('الطلبات المكتملة', 'Completed'),
                ),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              OpenOrdersTab(
                key: ValueKey('orders_$branchId'),
                user: widget.user,
                branchId: branchId,
              ),
              CompletedOrdersTab(
                key: ValueKey('completed_$branchId'),
                branchId: branchId,
                // الموظف يرى ما أتم دفعه فقط، والمدير يرى كل الطلبات المكتملة
                employeeId: widget.user.isAdmin ? null : widget.user.id,
              ),
            ],
          ),
        ),
      ),
    );
    // جلسة الأدمن بدأت من لوحة التحكم؛ لا نكررها هنا
    return isAdminSession ? screen : LoyaltySession(user: widget.user, child: screen);
  }
}
