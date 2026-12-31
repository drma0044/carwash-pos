import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_constants.dart';
import '../core/app_exception.dart';
import '../core/app_settings.dart';
import '../core/app_theme.dart';
import '../core/phone_utils.dart';
import '../models/user_model.dart';
import '../models/vip_customer_model.dart';
import '../services/loyalty_service.dart';
import 'loyalty_pass_card.dart';
import 'pull_to_refresh.dart';
import 'staff_notifications.dart';

bool _open = false;

/// يعرض الباركود المتغير (مرة واحدة فقط مهما تكرر الضغط).
Future<void> showDynamicQrDialog(BuildContext context, UserModel user) async {
  if (_open) return;
  _open = true;
  try {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => DynamicQrDialog(user: user),
    );
  } finally {
    _open = false;
  }
}

/// زر الباركود الثابت أعلى الشاشة.
class DynamicQrButton extends StatelessWidget {
  const DynamicQrButton({super.key, required this.user});

  final UserModel user;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('dynamic_qr_button'),
    tooltip: tr('باركود النجوم', 'Stars QR code'),
    onPressed: () => showDynamicQrDialog(context, user),
    style: IconButton.styleFrom(
      backgroundColor: AppColors.goldDeep,
      foregroundColor: AppColors.gold,
    ),
    icon: const Icon(Icons.qr_code_2_rounded),
  );
}

/// باركود يتجدد كل 30 ثانية أو فور استخدامه، ثم يعرض للكاشير نتيجة المسح.
class DynamicQrDialog extends StatefulWidget {
  const DynamicQrDialog({super.key, required this.user});

  final UserModel user;

  @override
  State<DynamicQrDialog> createState() => _DynamicQrDialogState();
}

class _DynamicQrDialogState extends State<DynamicQrDialog> with WidgetsBindingObserver {
  late String? _branchId =
      Branch.tryParse(AppSettings.instance.branchId)?.id ??
      Branch.tryParse(widget.user.branch)?.id ??
      Branch.only?.id;

  DynamicQr? _qr;
  DateTime? _expiresAt;
  String? _error;
  bool _loading = false;
  bool _paused = false;

  VipEvent? _result;
  String? _lastEventId;

  Timer? _ticker;
  Timer? _resultTimer;
  StreamSubscription<VipEvent?>? _results;

  int get _secondsLeft {
    final left = _expiresAt?.difference(DateTime.now()).inMilliseconds ?? 0;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _resultTimer?.cancel();
    _results?.cancel();
    super.dispose();
  }

  /// لا نطلب رموزاً والتطبيق في الخلفية.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _paused = state != AppLifecycleState.resumed;
    if (!_paused) _tick();
  }

  void _tick() {
    if (!mounted || _paused) return;
    if (_result == null && _error == null && _secondsLeft == 0) _refresh();
    setState(() {});
  }

  Future<void> _refresh() async {
    final branchId = _branchId;
    if (_loading || branchId == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final started = DateTime.now();
      final qr = await LoyaltyService.instance.createQr(branchId);
      if (_results == null) {
        // ما قبل هذه اللحظة مسح قديم لا يُعرض كنتيجة جديدة
        _lastEventId = (await LoyaltyService.instance.latestScan(qr.deviceId))?.id;
        if (!mounted) return;
        _listen(qr.deviceId);
      } else {
        // لا ننتظره حتى لا يتأخر الباركود الجديد
        unawaited(_checkMissedScan(qr.deviceId));
      }
      if (!mounted) return;
      setState(() {
        _qr = qr;
        // نحسب من لحظة الطلب حتى لا يعرض العداد وقتاً أطول من صلاحية الخادم
        _expiresAt = started.add(Duration(seconds: qr.seconds));
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _qr = null;
          _error = describeError(e);
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _listen(String deviceId) {
    if (_results != null) return;
    _results = LoyaltyService.instance.streamScanResult(deviceId).listen((event) {
      _onScan(event);
    }, onError: (Object e) => debugPrint('QR result: $e'));
  }

  void _onScan(VipEvent? event) {
    if (!mounted || event == null || event.id == _lastEventId) return;
    _lastEventId = event.id;
    _showResult(event);
  }

  /// مع الإنترنت الضعيف قد لا تصل نتيجة المسح وحدها، فنسأل الخادم مع كل باركود جديد.
  Future<void> _checkMissedScan(String deviceId) async {
    try {
      _onScan(
        await LoyaltyService.instance.latestScan(deviceId).timeout(const Duration(seconds: 10)),
      );
    } catch (e) {
      debugPrint('QR check: $e');
    }
  }

  /// السحب للأسفل: نتيجة آخر مسح إن لم تظهر، ثم باركود جديد.
  Future<void> _pull() async {
    if (_branchId == null || _result != null) return;
    final deviceId = _qr?.deviceId;
    if (deviceId != null && _results != null) await _checkMissedScan(deviceId);
    if (mounted && _result == null) await _refresh();
  }

  void _showResult(VipEvent event) {
    HapticFeedback.mediumImpact();
    setState(() {
      _result = event;
      _qr = null;
      _expiresAt = null;
    });
    _resultTimer?.cancel();
    // الغسلة المجانية تبقى حتى يؤكد الكاشير أنه رآها
    if (event.type == VipEventType.star) {
      _resultTimer = Timer(const Duration(seconds: 5), _next);
    }
  }

  void _next() {
    _resultTimer?.cancel();
    if (!mounted) return;
    setState(() => _result = null);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surfaceHigh,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: AppColors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: PullToRefresh(
          onRefresh: _pull,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: tr('الإشعارات', 'Notifications'),
                      color: AppColors.textSecondary,
                      onPressed: () => showStaffNotifications(context),
                      icon: const Icon(Icons.notifications_none_rounded),
                    ),
                    Expanded(
                      child: Image.asset(
                        BusinessInfo.logoAsset,
                        height: 38,
                        color: AppColors.logo,
                        colorBlendMode: BlendMode.srcIn,
                        errorBuilder: (_, _, _) => const SizedBox(height: 38),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('إغلاق', 'Close'),
                      color: AppColors.textSecondary,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_branchId == null)
                  _branchPicker()
                else if (_result != null)
                  _resultView(_result!)
                else
                  _qrView(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static TextStyle get _titleStyle =>
      TextStyle(color: AppColors.textPrimary, fontSize: 19, fontWeight: FontWeight.w700);
  static TextStyle get _bodyStyle =>
      TextStyle(color: AppColors.textSecondary, fontSize: 14.5, height: 1.5);
  static final _goldButton = FilledButton.styleFrom(
    backgroundColor: PassColors.gold,
    foregroundColor: PassColors.onGold,
    minimumSize: const Size.fromHeight(52),
  );

  Widget _branchPicker() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        tr('اختر فرع هذا الجهاز', 'Choose this device\'s branch'),
        textAlign: TextAlign.center,
        style: _titleStyle,
      ),
      const SizedBox(height: 16),
      for (final branch in Branch.values) ...[
        FilledButton(
          style: _goldButton,
          onPressed: () async {
            await AppSettings.instance.saveBranch(branch.id);
            if (!mounted) return;
            setState(() => _branchId = branch.id);
            _refresh();
          },
          child: Text(branch.name),
        ),
        const SizedBox(height: 10),
      ],
    ],
  );

  Widget _qrView() {
    final left = _secondsLeft;
    final total = _qr?.seconds ?? 30;
    return Column(
      children: [
        Text(tr('امسح واجمع نجمتك', 'Scan to collect your star'), style: _titleStyle),
        const SizedBox(height: 4),
        Text(
          tr('افتح كاميرا هاتفك ووجهها نحو الباركود', 'Point your phone camera at the code'),
          textAlign: TextAlign.center,
          style: _bodyStyle,
        ),
        const SizedBox(height: 18),
        Container(
          width: 264,
          height: 264,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border),
          ),
          child: _error != null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: qrInk, fontSize: 14.5),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _refresh,
                      child: Text(tr('إعادة المحاولة', 'Try again')),
                    ),
                  ],
                )
              : _qr == null || left == 0
              ? const Center(child: CircularProgressIndicator(color: qrInk))
              // الباركود LTR دائماً حتى لا ينعكس
              : Directionality(
                  textDirection: TextDirection.ltr,
                  child: QrImageView(
                    data: _qr!.url,
                    padding: EdgeInsets.zero,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: qrInk),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: qrInk,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: 62,
          height: 62,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CircularProgressIndicator(
                value: left / total,
                strokeWidth: 5,
                strokeCap: StrokeCap.round,
                color: AppColors.logo,
                backgroundColor: AppColors.surfaceHighest,
              ),
              Center(
                child: Text(
                  '$left',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(Branch.displayName(_branchId), style: _bodyStyle),
      ],
    );
  }

  Widget _resultView(VipEvent event) {
    final (title, body) = switch (event.type) {
      VipEventType.star => (tr('تمت إضافة نجمة', 'Star added'), PhoneUtils.display(event.phone)),
      VipEventType.completed => (
        tr('أكمل 5 نجوم!', '5 stars completed!'),
        tr('الغسلة المجانية جاهزة لزيارته القادمة.', 'The free wash is ready for the next visit.'),
      ),
      VipEventType.redeemed => (
        tr('غسلة مجانية: لا تأخذ مبلغاً', 'Free wash: do not charge'),
        tr(
          'تم صرف الغسلة المجانية وتسجيلها، وبدأت دورة جديدة.',
          'The free wash was redeemed and logged. A new round has started.',
        ),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, textAlign: TextAlign.center, style: _titleStyle.copyWith(fontSize: 22)),
        const SizedBox(height: 4),
        Text(
          body,
          textAlign: TextAlign.center,
          textDirection: event.type == VipEventType.star ? TextDirection.ltr : null,
          style: _bodyStyle,
        ),
        const SizedBox(height: 16),
        LoyaltyPassCard(
          name: event.name,
          stars: event.stars,
          hasFreeWash: event.hasFreeWash,
          branchId: event.branchId.isEmpty ? _branchId! : event.branchId,
        ),
        const SizedBox(height: 18),
        FilledButton(
          style: _goldButton,
          onPressed: _next,
          child: Text(
            event.type == VipEventType.star
                ? tr('العميل التالي', 'Next customer')
                : tr('تم', 'Done'),
          ),
        ),
      ],
    );
  }
}
