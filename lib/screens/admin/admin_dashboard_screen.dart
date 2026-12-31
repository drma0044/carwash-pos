import 'package:flutter/material.dart';

import '../../core/app_settings.dart';
import '../../core/app_constants.dart';
import '../../core/app_theme.dart';
import '../../models/user_model.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/dynamic_qr_dialog.dart';
import '../../widgets/staff_notifications.dart';
import '../employee/employee_pos_screen.dart';
import '../shared/session_guard.dart';
import 'customers_marketing_tab.dart';
import 'ratings_admin_tab.dart';
import 'reports_tab.dart';
import 'services_management_tab.dart';
import 'users_management_tab.dart';
import 'settings_tab.dart';
import 'vip_customers_tab.dart';

class _AdminSection {
  const _AdminSection(this.title, this.shortTitle, this.icon, this.selectedIcon);

  final String title;
  final String shortTitle;
  final IconData icon;
  final IconData selectedIcon;
}

/// لوحة تحكم الأدمن بأقسامها السبعة.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, required this.user});

  final UserModel user;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  List<_AdminSection> get _sections => [
    _AdminSection(
      tr('إدارة الخدمات والأسعار', 'Services & Prices'),
      tr('الخدمات', 'Services'),
      Icons.local_car_wash_outlined,
      Icons.local_car_wash,
    ),
    _AdminSection(
      tr('المستخدمون ورموز الدخول', 'Users & PIN Codes'),
      tr('المستخدمون', 'Users'),
      Icons.badge_outlined,
      Icons.badge,
    ),
    _AdminSection(
      tr('التقارير وسجل الفواتير', 'Reports & Invoices'),
      tr('التقارير', 'Reports'),
      Icons.bar_chart_outlined,
      Icons.bar_chart,
    ),
    _AdminSection(
      tr('العملاء', 'Customers'),
      tr('العملاء', 'Customers'),
      Icons.campaign_outlined,
      Icons.campaign,
    ),
    _AdminSection(
      tr('العملاء المميزين', 'VIP Customers'),
      tr('المميزين', 'VIP'),
      Icons.workspace_premium_outlined,
      Icons.workspace_premium,
    ),
    _AdminSection(
      tr('التقييمات ⭐', 'Ratings ⭐'),
      tr('التقييمات', 'Ratings'),
      Icons.star_outline_rounded,
      Icons.star_rounded,
    ),
    _AdminSection(
      tr('الإعدادات', 'Settings'),
      tr('الإعدادات', 'Settings'),
      Icons.settings_outlined,
      Icons.settings,
    ),
  ];

  int _index = 0;

  /// الأقسام تُبنى عند أول فتح فقط ثم يُحتفظ بحالتها.
  final Set<int> _visited = {0};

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

  void _select(int index) {
    setState(() {
      _index = index;
      _visited.add(index);
    });
  }

  Widget _buildSection(int index) {
    switch (index) {
      case 0:
        return ServicesManagementTab(currentUser: widget.user);
      case 1:
        return UsersManagementTab(currentUser: widget.user);
      case 2:
        return ReportsTab(currentUser: widget.user);
      case 3:
        return const CustomersMarketingTab();
      case 4:
        return const VipCustomersTab();
      case 5:
        return const RatingsAdminTab();
      default:
        return SettingsTab(currentUser: widget.user);
    }
  }

  Future<void> _openPos() async {
    // الكاشير يفتح مباشرة على فرع الجهاز؛ ويُسأل عن الفرع مرة واحدة فقط إذا لم يُحدد
    var branch = Branch.tryParse(AppSettings.instance.branchId) ?? Branch.only;
    branch ??= await showModalBottomSheet<Branch>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'اختر فرع هذا الجهاز (يمكن تغييره لاحقاً من الإعدادات):',
                  'Choose this device\'s branch (you can change it later in Settings):',
                ),
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              for (final branch in Branch.values) ...[
                Card(
                  child: ListTile(
                    leading: Icon(Icons.storefront, color: AppColors.gold),
                    title: Text(branch.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).pop(branch),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
    if (branch == null || !mounted) return;
    if (AppSettings.instance.branchId != branch.id) {
      await AppSettings.instance.saveBranch(branch.id);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EmployeePosScreen(user: widget.user, branchId: branch!.id),
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final confirmed = await confirmDialog(
      context,
      title: tr('تسجيل الخروج', 'Log out'),
      message: tr(
        'هل تريد تسجيل الخروج من لوحة التحكم؟',
        'Do you want to log out of the dashboard?',
      ),
      confirmText: tr('تسجيل الخروج', 'Log out'),
    );
    if (confirmed && mounted) logoutToPinScreen(context);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final section = _sections[_index];

    final content = IndexedStack(
      index: _index,
      children: [
        for (var i = 0; i < _sections.length; i++)
          _visited.contains(i) ? _buildSection(i) : const SizedBox.shrink(),
      ],
    );

    return LoyaltySession(
      user: widget.user,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_index != 0) {
            _select(0);
          } else {
            _confirmLogout();
          }
        },
        child: Scaffold(
          appBar: AppBar(
            titleSpacing: 14,
            title: Row(
              children: [
                const AppLogo(size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section.title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        tr(
                          'لوحة تحكم الأدمن • ${widget.user.displayName}',
                          'Admin dashboard • ${widget.user.displayName}',
                        ),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: AppColors.gold),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              DynamicQrButton(user: widget.user),
              IconButton(
                tooltip: tr('فتح نقطة البيع', 'Open point of sale'),
                onPressed: _openPos,
                icon: Icon(Icons.point_of_sale, color: AppColors.emerald),
              ),
              IconButton(
                tooltip: tr('تسجيل الخروج', 'Log out'),
                onPressed: _confirmLogout,
                icon: Icon(Icons.logout, color: AppColors.danger),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: wide
              ? Row(
                  children: [
                    NavigationRail(
                      selectedIndex: _index,
                      onDestinationSelected: _select,
                      labelType: NavigationRailLabelType.all,
                      destinations: [
                        for (final s in _sections)
                          NavigationRailDestination(
                            icon: Icon(s.icon),
                            selectedIcon: Icon(s.selectedIcon),
                            label: Text(s.shortTitle),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: content),
                  ],
                )
              : content,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: _select,
                  // 7 أقسام: الاسم للقسم المفتوح فقط حتى لا تتزاحم على الهواتف
                  labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
                  destinations: [
                    for (final s in _sections)
                      NavigationDestination(
                        icon: Icon(s.icon),
                        selectedIcon: Icon(s.selectedIcon),
                        label: s.shortTitle,
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
