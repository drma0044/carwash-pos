import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_exception.dart';
import '../../core/app_settings.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../../core/phone_utils.dart';
import '../../models/app_enums.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/order_model.dart';
import '../../models/service_model.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/pull_to_refresh.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/pricing_dialogs.dart';
import 'payment_screen.dart';

IconData vehicleIconFor(VehicleType? type) =>
    type == VehicleType.pickup4x4 ? Icons.local_shipping : Icons.directions_car_filled;

/// سيارة قيد الإدخال في الطلب: رقمها وفئتها وسلة خدماتها.
class _CarDraft {
  _CarDraft({
    required this.id,
    String number = '',
    String code = '',
    this.type = VehicleType.saloon,
    this.original,
  }) : number = TextEditingController(text: number),
       code = TextEditingController(text: code);

  final String id;
  final TextEditingController number;
  final TextEditingController code;
  VehicleType type;

  /// معرف الخدمة ← العدد (بترتيب الإضافة).
  final Map<String, int> cart = {};

  /// البنود المحفوظة سابقاً (احتياطاً إذا حُذفت الخدمة من القائمة).
  final Map<String, InvoiceItem> stored = {};

  /// السيارة كما كانت في الطلب المحفوظ (للحفاظ على حالة الإشعار والدفع).
  final CarItem? original;

  /// السيارة المدفوعة لا تُعدّل.
  bool get locked => original?.isPaid ?? false;

  /// مفتاح السيارة المختارة من سيارات العميل المسجلة (null = سيارة جديدة).
  String? savedKey;

  int get count => cart.values.fold(0, (n, q) => n + q);

  void dispose() {
    number.dispose();
    code.dispose();
  }
}

/// شاشة (خدمة جديدة) أو تعديل طلب نشط — ثلاث صفحات:
/// 1. العميل والسيارات: رقم الهاتف (مع اقتراحات)، ثم سيارة أو أكثر لنفس الطلب.
/// 2. الخدمات: لكل سيارة خدماتها حسب فئتها.
/// 3. السلة: الخدمات مقسمة حسب السيارة + الخصم والضريبة (بالقلم) + الإجمالي.
/// وفي الأسفل دائماً: الإجمالي مع زري (حفظ الطلب) و(دفع).
class OrderFormScreen extends StatefulWidget {
  const OrderFormScreen({super.key, required this.user, required this.branchId, this.order});

  final UserModel user;
  final String branchId;

  /// null = طلب جديد.
  final OrderModel? order;

  @override
  State<OrderFormScreen> createState() => _OrderFormScreenState();
}

class _OrderFormScreenState extends State<OrderFormScreen> with SingleTickerProviderStateMixin {
  static const _customerTab = 0;
  static const _servicesTab = 1;
  static const _cartTab = 2;

  late final TabController _tabs = TabController(length: 3, vsync: this);
  final _customerFormKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();

  late final Stream<List<ServiceModel>> _servicesStream;
  List<ServiceModel> _services = const [];

  /// ضريبة وخصم هذا الطلب (تبدأ بالقيم الافتراضية من الإعدادات وتُعدل بالقلم).
  double _taxRate = 0;
  Discount _discount = Discount.none;

  /// سيارات الطلب، والسيارة النشطة في صفحة الخدمات.
  final List<_CarDraft> _cars = [];
  int _active = 0;

  Timer? _lookupDebounce;
  Timer? _suggestDebounce;
  Timer? _carSearchDebounce;
  List<CustomerModel> _suggestions = const [];
  bool _lookingUp = false;
  bool _lookupDone = false;
  CustomerModel? _customer;
  String? _lookupPhone;

  /// عميل وُجد برقم سيارة مكتوب (عندما يبدأ الموظف برقم السيارة بدل الهاتف).
  CustomerModel? _carMatch;
  String? _carMatchFor;

  bool _busy = false;

  /// تُفعّل رسائل الحقول بعد أول محاولة حفظ ببيانات ناقصة.
  bool _customerValidated = false;

  bool get _isEdit => widget.order != null;

  @override
  void initState() {
    super.initState();
    _servicesStream = FirestoreService.instance.streamServices(
      branchId: widget.branchId,
      activeOnly: true,
    );
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging) setState(() {});
    });

    final order = widget.order;
    if (order != null) {
      _phoneController.text = order.customerPhone.startsWith(PhoneUtils.omanCountryCode)
          ? order.customerPhone.substring(PhoneUtils.omanCountryCode.length)
          : order.customerPhone;
      for (final car in order.cars) {
        final draft = _CarDraft(
          id: car.id,
          number: car.carNumber,
          code: car.carCode,
          type: car.vehicleType,
          original: car,
        );
        for (final item in car.services) {
          draft.cart[item.serviceId] = item.quantity;
          draft.stored[item.serviceId] = item;
        }
        _cars.add(draft);
      }
      _active = _cars.indexWhere((c) => !c.locked).clamp(0, _cars.length - 1);
      _discount = order.discount;
      _taxRate = order.taxRate;
      _lookupCustomer(order.customerPhone, autofill: false);
    } else {
      _cars.add(_CarDraft(id: CarItem.create().id));
      _loadDefaults();
    }
  }

  @override
  void dispose() {
    _lookupDebounce?.cancel();
    _suggestDebounce?.cancel();
    _carSearchDebounce?.cancel();
    _tabs.dispose();
    _phoneController.dispose();
    for (final car in _cars) {
      car.dispose();
    }
    super.dispose();
  }

  /// الضريبة والخصم الافتراضيان من الإعدادات (للطلب الجديد فقط).
  /// يحدّث الخدمات والأسعار فقط، ولا يمس ما أُدخل في الطلب.
  Future<void> _refreshServices() => FirestoreService.instance.refreshServices(widget.branchId);

  Future<void> _loadDefaults() async {
    try {
      final results = await Future.wait([
        FirestoreService.instance.getTaxRate(),
        FirestoreService.instance.getDefaultDiscount(),
      ]);
      if (!mounted) return;
      setState(() {
        _taxRate = results[0] as double;
        _discount = results[1] as Discount;
      });
    } catch (_) {
      // تبقى القيم صفراً ويمكن تعديلها بالقلم
    }
  }

  Future<void> _editDiscount(double subtotal) async {
    final discount = await showOrderDiscountDialog(context, current: _discount, subtotal: subtotal);
    if (discount != null && mounted) setState(() => _discount = discount);
  }

  Future<void> _editTax() async {
    final rate = await showOrderTaxDialog(context, current: _taxRate);
    if (rate != null && mounted) setState(() => _taxRate = rate);
  }

  // ---------------------------------------------------------------------------
  // السيارات والسلة
  // ---------------------------------------------------------------------------

  _CarDraft get _activeCar => _cars[_active.clamp(0, _cars.length - 1)];

  int get _itemCount => _cars.fold(0, (n, car) => n + car.count);

  /// خدمات السيارة بالأسعار الحالية لفئتها.
  List<InvoiceItem> _itemsOf(_CarDraft car) {
    if (car.locked) return car.original!.pricedServices;
    final byId = {for (final service in _services) service.id: service};
    final items = <InvoiceItem>[];
    car.cart.forEach((id, quantity) {
      final service = byId[id];
      final price = service?.priceFor(car.type);
      if (service != null && price != null) {
        items.add(
          InvoiceItem(
            serviceId: service.id,
            name: service.nameAr,
            nameEn: service.nameEn,
            price: price,
            quantity: quantity,
            vehicleType: car.type,
          ),
        );
      } else if (car.stored[id] != null) {
        final stored = car.stored[id]!;
        items.add(
          InvoiceItem(
            serviceId: stored.serviceId,
            name: stored.name,
            nameEn: stored.nameEn,
            price: stored.price,
            quantity: quantity,
            vehicleType: car.type,
          ),
        );
      }
    });
    return items;
  }

  /// سيارات الطلب بصيغة الحفظ (مع الحفاظ على حالة الإشعار والدفع).
  List<CarItem> get _carItems => [
    for (final car in _cars)
      if (car.locked)
        car.original!
      else
        (car.original ?? CarItem(id: car.id, carNumber: '', vehicleType: car.type)).copyWith(
          carNumber: car.number.text.trim(),
          carCode: car.code.text.trim(),
          vehicleType: car.type,
          services: _itemsOf(car),
        ),
  ];

  List<InvoiceItem> get _allItems => [for (final car in _cars) ..._itemsOf(car)];

  void _add(ServiceModel service) {
    final car = _activeCar;
    if (car.locked) return;
    HapticFeedback.selectionClick();
    setState(() => car.cart[service.id] = (car.cart[service.id] ?? 0) + 1);
    final carName = car.number.text.trim().isEmpty
        ? tr('السيارة ${_active + 1}', 'Car ${_active + 1}')
        : car.number.text.trim();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 1100),
          behavior: SnackBarBehavior.floating,
          content: Text(
            tr(
              'أُضيف لـ $carName: ${car.type.shortLabel} - ${service.name}',
              'Added to $carName: ${car.type.shortLabel} - ${service.name}',
            ),
          ),
          action: SnackBarAction(
            label: tr('السلة', 'Cart'),
            onPressed: () => _tabs.animateTo(_cartTab),
          ),
        ),
      );
  }

  void _changeQuantity(_CarDraft car, String serviceId, int delta) {
    setState(() {
      final next = (car.cart[serviceId] ?? 0) + delta;
      if (next <= 0) {
        car.cart.remove(serviceId);
      } else {
        car.cart[serviceId] = next;
      }
    });
  }

  void _setCarType(_CarDraft car, VehicleType type) {
    if (car.locked || car.type == type) return;
    setState(() {
      car.type = type;
      // إبقاء الخدمات المتوفرة للفئة الجديدة فقط (بسعرها الجديد)
      car.cart.removeWhere((id, _) {
        final service = _services.where((s) => s.id == id).firstOrNull;
        return service != null && !service.availableFor(type);
      });
    });
  }

  void _addCar() {
    setState(() {
      _cars.add(_CarDraft(id: CarItem.create().id, type: _cars.last.type));
      _active = _cars.length - 1;
    });
  }

  Future<void> _removeCar(int index) async {
    final car = _cars[index];
    if (car.locked || _cars.length == 1) return;
    if (car.count > 0) {
      final confirmed = await confirmDialog(
        context,
        title: tr('حذف السيارة من الطلب', 'Remove car from order'),
        message: tr(
          'سيتم حذف السيارة ${index + 1} وخدماتها (${car.count}) من هذا الطلب.',
          'Car ${index + 1} and its ${car.count} services will be removed from this order.',
        ),
        confirmText: tr('حذف', 'Remove'),
        destructive: true,
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _cars.removeAt(index).dispose();
      _active = _active.clamp(0, _cars.length - 1);
    });
  }

  void _useSavedCar(_CarDraft car, CustomerCar saved) {
    setState(() {
      car.savedKey = saved.key;
      car.number.text = saved.carNumber;
      car.code.text = saved.carCode;
      if (car.type != saved.vehicleType) _setCarType(car, saved.vehicleType);
    });
  }

  void _useNewCar(_CarDraft car) {
    setState(() {
      car.savedKey = null;
      car.number.clear();
      car.code.clear();
    });
  }

  // ---------------------------------------------------------------------------
  // العميل: البحث والاقتراحات
  // ---------------------------------------------------------------------------

  /// بادئة البحث بالصيغة الدولية: "9123" ← "9689123".
  static String? _phonePrefix(String value) {
    final digits = Formatters.normalizeDigits(value).replaceAll(RegExp(r'\D'), '');
    if (digits.length < 3) return null;
    if (digits.startsWith('00968')) return digits.substring(2);
    if (digits.startsWith('968') && digits.length > PhoneUtils.omanLocalLength) return digits;
    return '${PhoneUtils.omanCountryCode}$digits';
  }

  void _suggest(String value) {
    _suggestDebounce?.cancel();
    final prefix = _phonePrefix(value);
    if (prefix == null) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = const []);
      return;
    }
    _suggestDebounce = Timer(const Duration(milliseconds: 250), () async {
      List<CustomerModel> found;
      try {
        found = await FirestoreService.instance.searchCustomersByPhone(widget.branchId, prefix);
      } catch (_) {
        found = const [];
      }
      if (!mounted || _phonePrefix(_phoneController.text) != prefix) return;
      final complete = PhoneUtils.normalize(_phoneController.text);
      setState(() => _suggestions = found.where((c) => c.phone != complete).toList());
    });
  }

  /// اختيار عميل (من الاقتراحات أو من البحث برقم السيارة).
  void _pickCustomer(CustomerModel customer) {
    final local = customer.phone.startsWith(PhoneUtils.omanCountryCode)
        ? customer.phone.substring(PhoneUtils.omanCountryCode.length)
        : customer.phone;
    _phoneController.text = local;
    _phoneController.selection = TextSelection.collapsed(offset: local.length);
    _lookupDebounce?.cancel();
    setState(() {
      _suggestions = const [];
      _carMatch = null;
      _lookupPhone = customer.phone;
      _lookingUp = false;
      _lookupDone = true;
      _customer = customer;
    });
    _autofillFirstCar(customer);
    FocusScope.of(context).unfocus();
  }

  /// تعبئة السيارة الأولى الفارغة بآخر سيارة للعميل.
  void _autofillFirstCar(CustomerModel customer) {
    if (customer.cars.isEmpty) return;
    final car = _cars.first;
    if (car.locked || car.number.text.trim().isNotEmpty) {
      // إذا كانت مكتوبة وتطابق سيارة مسجلة: نحدد شارتها
      final key = CustomerCar.normalizeCarKey(car.number.text, car.code.text);
      if (customer.cars.any((c) => c.key == key)) setState(() => car.savedKey = key);
      return;
    }
    _useSavedCar(car, customer.cars.first);
  }

  void _onPhoneChanged(String value) {
    _lookupDebounce?.cancel();
    _suggest(value);
    final normalized = PhoneUtils.normalize(value);
    if (normalized == null) {
      setState(() {
        _lookupPhone = null;
        _lookingUp = false;
        _lookupDone = false;
        _customer = null;
      });
      return;
    }
    setState(() {});
    if (normalized == _lookupPhone) return;
    _lookupDebounce = Timer(const Duration(milliseconds: 400), () => _lookupCustomer(normalized));
  }

  Future<void> _lookupCustomer(String phone, {bool autofill = true}) async {
    setState(() {
      _lookupPhone = phone;
      _lookingUp = true;
      _lookupDone = false;
    });
    CustomerModel? customer;
    try {
      customer = await FirestoreService.instance.getCustomer(widget.branchId, phone);
    } catch (_) {
      customer = null;
    }
    if (!mounted || _lookupPhone != phone) return;
    setState(() {
      _lookingUp = false;
      _lookupDone = true;
      _customer = customer;
    });
    if (customer != null && autofill) _autofillFirstCar(customer);
  }

  /// البحث برقم السيارة (إذا بدأ الموظف برقم السيارة ولم يكتب الهاتف بعد).
  void _onCarNumberChanged(_CarDraft car, String value) {
    setState(() {
      // تعديل الرقم يدوياً يلغي اختيار الشارة
      if (car.savedKey != null &&
          car.savedKey != CustomerCar.normalizeCarKey(value, car.code.text)) {
        car.savedKey = null;
      }
    });
    _carSearchDebounce?.cancel();
    final number = value.trim();
    if (PhoneUtils.isValid(_phoneController.text) || number.length < 2) {
      if (_carMatch != null) setState(() => _carMatch = null);
      return;
    }
    _carSearchDebounce = Timer(const Duration(milliseconds: 400), () async {
      List<CustomerModel> found;
      try {
        found = await FirestoreService.instance.searchCustomersByCar(widget.branchId, number);
      } catch (_) {
        found = const [];
      }
      if (!mounted || car.number.text.trim() != number) return;
      setState(() {
        _carMatch = found.firstOrNull;
        _carMatchFor = car.id;
      });
    });
  }

  // ---------------------------------------------------------------------------
  // الحفظ والدفع
  // ---------------------------------------------------------------------------

  bool get _customerValid =>
      PhoneUtils.isValid(_phoneController.text) &&
      _cars.every((car) => car.number.text.trim().isNotEmpty);

  /// يحفظ الطلب ويعيده (أو null مع نقل الموظف للصفحة الناقصة).
  Future<OrderModel?> _save() async {
    FocusScope.of(context).unfocus();
    if (!_customerValid) {
      _tabs.animateTo(_customerTab);
      setState(() => _customerValidated = true);
      showAppSnack(
        context,
        tr('أكمل رقم الهاتف ورقم كل سيارة', 'Complete the phone and every car number'),
        type: SnackType.error,
      );
      return null;
    }
    for (var i = 0; i < _cars.length; i++) {
      if (_cars[i].locked) continue;
      if (_itemsOf(_cars[i]).isEmpty) {
        setState(() => _active = i);
        _tabs.animateTo(_servicesTab);
        showAppSnack(
          context,
          tr(
            'اختر خدمة واحدة على الأقل للسيارة ${i + 1} (${_cars[i].number.text.trim()})',
            'Select at least one service for car ${i + 1} (${_cars[i].number.text.trim()})',
          ),
          type: SnackType.error,
        );
        return null;
      }
    }

    final previous = widget.order;
    final draft = OrderModel(
      id: previous?.id ?? '',
      orderNumber: previous?.orderNumber ?? 0,
      branchId: widget.branchId,
      customerPhone: PhoneUtils.normalize(_phoneController.text)!,
      cars: _carItems,
      discount: _discount,
      taxRate: _taxRate,
      employeeName: previous?.employeeName ?? widget.user.name,
      employeeId: previous?.employeeId ?? widget.user.id,
      paidAmount: previous?.paidAmount ?? 0,
      paidDiscount: previous?.paidDiscount ?? 0,
      invoiceIds: previous?.invoiceIds ?? const [],
    );

    setState(() => _busy = true);
    try {
      return await FirestoreService.instance.saveOrder(draft, employee: widget.user);
    } catch (e) {
      if (mounted) {
        await showMessageDialog(
          context,
          title: tr('تعذر حفظ الطلب', 'Could not save the order'),
          message: describeError(e),
          icon: Icons.error_outline,
          color: AppColors.danger,
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveOnly() async {
    final order = await _save();
    if (order == null || !mounted) return;
    showAppSnack(
      context,
      tr(
        'تم حفظ الطلب ${order.displayNumber} في الطلبات النشطة',
        'Order ${order.displayNumber} saved to active orders',
      ),
      type: SnackType.success,
    );
    Navigator.of(context).pop();
  }

  Future<void> _saveAndPay() async {
    final order = await _save();
    if (order == null || !mounted) return;
    if (order.unpaidCars.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PaymentScreen(user: widget.user, order: order),
      ),
    );
  }

  bool get _dirty => _cars.any((car) => !car.locked && car.count > 0);

  Future<void> _confirmLeave() async {
    final leave = await confirmDialog(
      context,
      title: tr('الخروج بدون حفظ؟', 'Leave without saving?'),
      message: tr(
        'الطلب يحتوي على خدمات لم تُحفظ. هل تريد الخروج وتجاهلها؟',
        'The order has unsaved services. Leave and discard them?',
      ),
      confirmText: tr('خروج', 'Leave'),
      cancelText: tr('البقاء', 'Stay'),
      destructive: true,
    );
    if (leave && mounted) Navigator.of(context).pop();
  }

  // ---------------------------------------------------------------------------
  // الواجهة
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    return PopScope(
      canPop: !_dirty || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: StreamBuilder<List<ServiceModel>>(
        stream: _servicesStream,
        builder: (context, snapshot) {
          if (snapshot.hasData) _services = snapshot.data!;
          final totals = OrderTotals.of(_allItems, _taxRate, _discount);
          final count = _itemCount;
          return Scaffold(
            appBar: AppBar(
              title: Text(
                _isEdit
                    ? tr('تعديل الطلب ${order!.displayNumber}', 'Edit order ${order.displayNumber}')
                    : tr('خدمة جديدة', 'New service'),
              ),
              bottom: TabBar(
                controller: _tabs,
                tabs: [
                  Tab(
                    icon: Icon(
                      _customerValid ? Icons.how_to_reg : Icons.person_outline,
                      color: _customerValid ? AppColors.emerald : null,
                    ),
                    text: tr('العميل', 'Customer'),
                  ),
                  Tab(
                    icon: const Icon(Icons.local_car_wash_outlined),
                    text: tr('الخدمات', 'Services'),
                  ),
                  Tab(
                    icon: Badge(
                      isLabelVisible: count > 0,
                      label: Text('$count'),
                      backgroundColor: AppColors.emerald,
                      textColor: AppColors.onAccent,
                      child: const Icon(Icons.shopping_cart_outlined),
                    ),
                    text: tr('السلة', 'Cart'),
                  ),
                ],
              ),
            ),
            body: Column(
              children: [
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      _KeepAlive(child: _customerPage()),
                      _KeepAlive(child: _servicesPage(snapshot)),
                      _KeepAlive(child: _cartPage(totals)),
                    ],
                  ),
                ),
                _bottomBar(totals, count),
              ],
            ),
          );
        },
      ),
    );
  }

  // ---------------------------- 1. العميل والسيارات --------------------------

  Widget _customerPage() {
    final normalized = PhoneUtils.normalize(_phoneController.text);
    final helper = normalized == null
        ? tr(
            'اكتب أول أرقام الهاتف لتظهر اقتراحات العملاء — يُضاف 968 تلقائياً',
            'Type the first digits to see customer suggestions — 968 is added automatically',
          )
        : tr(
            'ستُرسل الرسائل إلى: ${Formatters.ltr(PhoneUtils.display(normalized))}',
            'Messages go to: ${Formatters.ltr(PhoneUtils.display(normalized))}',
          );

    Widget? suffix;
    if (_lookingUp) {
      suffix = const Padding(
        padding: EdgeInsets.all(14),
        child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    } else if (_customer != null) {
      suffix = Icon(Icons.verified, color: AppColors.emerald);
    }

    return Form(
      key: _customerFormKey,
      autovalidateMode: _customerValidated ? AutovalidateMode.always : AutovalidateMode.disabled,
      child: PullToRefresh(
        onRefresh: _refreshServices,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: [
            MaxWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(
                    title: tr('رقم العميل', 'Customer phone'),
                    icon: Icons.phone_iphone,
                  ),
                  TextFormField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s٠-٩]'))],
                    decoration: InputDecoration(
                      labelText: tr('رقم التلفون', 'Phone number'),
                      hintText: '9XXXXXXX',
                      prefixIcon: const Icon(Icons.phone_iphone),
                      suffixIcon: suffix,
                      helperText: helper,
                      helperMaxLines: 2,
                    ),
                    validator: (value) => PhoneUtils.isValid(value ?? '')
                        ? null
                        : tr(
                            'أدخل رقم هاتف صحيح (8 أرقام)',
                            'Enter a valid phone number (8 digits)',
                          ),
                    onChanged: _onPhoneChanged,
                  ),
                  if (_suggestions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _SuggestionsBox(customers: _suggestions, onPick: _pickCustomer),
                  ],
                  if (_lookupDone) ...[
                    const SizedBox(height: 10),
                    CustomerBanner(customer: _customer),
                  ],
                  const SizedBox(height: 22),
                  SectionHeader(
                    title: tr(
                      'سيارات الطلب (${_cars.length})',
                      'Cars in this order (${_cars.length})',
                    ),
                    icon: Icons.directions_car,
                  ),
                  for (var i = 0; i < _cars.length; i++) ...[
                    _carCard(i),
                    const SizedBox(height: 12),
                  ],
                  OutlinedButton.icon(
                    key: const ValueKey('add_car_button'),
                    onPressed: _addCar,
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    icon: const Icon(Icons.add),
                    label: Text(tr('إضافة سيارة أخرى لنفس الطلب', 'Add another car to this order')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _carCard(int index) {
    final car = _cars[index];
    final locked = car.locked;
    final saved = _customer?.cars ?? const <CustomerCar>[];
    final subtotal = OrderTotals.of(_itemsOf(car), 0).subtotal;
    final match = _carMatchFor == car.id ? _carMatch : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: index == _active && !locked
              ? AppColors.emerald.withValues(alpha: 0.6)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: AppColors.emeraldDeep,
                child: Text(
                  '${index + 1}',
                  style: TextStyle(color: AppColors.emerald, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('السيارة ${index + 1}', 'Car ${index + 1}'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                ),
              ),
              if (locked)
                Pill(text: tr('مدفوعة ✓', 'Paid ✓'), color: AppColors.emerald)
              else if (_cars.length > 1)
                IconButton(
                  tooltip: tr('حذف السيارة', 'Remove car'),
                  onPressed: () => _removeCar(index),
                  icon: Icon(Icons.delete_outline, color: AppColors.danger),
                ),
            ],
          ),
          if (!locked && saved.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final c in saved)
                  ChoiceChip(
                    showCheckmark: false,
                    avatar: Icon(vehicleIconFor(c.vehicleType), size: 18),
                    label: Text('${c.carDisplay} - ${c.vehicleType.shortLabel}'),
                    selected: car.savedKey == c.key,
                    onSelected: (_) => _useSavedCar(car, c),
                  ),
                ChoiceChip(
                  showCheckmark: false,
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(tr('سيارة جديدة', 'New car')),
                  selected: car.savedKey == null && car.number.text.trim().isEmpty,
                  onSelected: (_) => _useNewCar(car),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: car.number,
                    enabled: !locked,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    onChanged: (value) => _onCarNumberChanged(car, value),
                    decoration: InputDecoration(
                      labelText: tr('رقم السيارة', 'Car number'),
                      hintText: '12345',
                      prefixIcon: const Icon(Icons.pin_outlined),
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? tr('أدخل رقم السيارة', 'Enter the car number')
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: car.code,
                    enabled: !locked,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      labelText: tr('الرمز', 'Code'),
                      hintText: tr('أ ب', 'A B'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (match != null) ...[
            const SizedBox(height: 8),
            Material(
              color: AppColors.emerald.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                dense: true,
                leading: Icon(Icons.person_search, color: AppColors.emerald),
                title: Text(
                  tr('هذه السيارة مسجلة لعميل', 'This car belongs to a customer'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: LtrText(PhoneUtils.display(match.phone)),
                trailing: TextButton(
                  onPressed: () => _pickCustomer(match),
                  child: Text(tr('استخدام', 'Use')),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: SegmentedButton<VehicleType>(
              showSelectedIcon: false,
              segments: [
                for (final type in VehicleType.values)
                  ButtonSegment(
                    value: type,
                    icon: Icon(vehicleIconFor(type)),
                    label: Text(type.shortLabel),
                  ),
              ],
              selected: {car.type},
              onSelectionChanged: locked ? null : (s) => _setCarType(car, s.first),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  car.count == 0
                      ? tr('لم تُختر خدمات بعد', 'No services yet')
                      : tr(
                          '${car.count} خدمة • ${Formatters.money(subtotal)}',
                          '${car.count} services • ${Formatters.money(subtotal)}',
                        ),
                  style: TextStyle(
                    color: car.count == 0 ? AppColors.textMuted : AppColors.gold,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!locked)
                TextButton.icon(
                  onPressed: () {
                    setState(() => _active = index);
                    _tabs.animateTo(_servicesTab);
                  },
                  icon: const Icon(Icons.local_car_wash_outlined, size: 18),
                  label: Text(tr('اختيار الخدمات', 'Choose services')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------- 2. الخدمات ----------------------------------

  Widget _servicesPage(AsyncSnapshot<List<ServiceModel>> snapshot) {
    final car = _activeCar;
    final typeServices = _services.where((s) => s.availableFor(car.type)).toList();
    Widget body;
    if (car.locked) {
      body = EmptyState(
        icon: Icons.lock_outline,
        message: tr(
          'هذه السيارة مدفوعة ولا يمكن تعديل خدماتها.',
          'This car is paid and cannot be edited.',
        ),
      );
    } else if (snapshot.hasError) {
      body = ErrorState(message: describeError(snapshot.error!));
    } else if (!snapshot.hasData) {
      body = const Padding(padding: EdgeInsets.all(24), child: LoadingView());
    } else if (typeServices.isEmpty) {
      body = EmptyState(
        icon: Icons.local_car_wash,
        message: tr(
          'لا توجد خدمات متاحة لـ ${car.type.label} في هذا الفرع.',
          'No services available for ${car.type.label} in this branch.',
        ),
      );
    } else {
      body = LayoutBuilder(
        builder: (context, constraints) {
          const spacing = 10.0;
          final columns = constraints.maxWidth >= 720 ? 3 : 2;
          final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (final service in typeServices)
                SizedBox(
                  width: width,
                  child: _ServiceTile(
                    service: service,
                    price: service.priceFor(car.type)!,
                    quantity: car.cart[service.id] ?? 0,
                    onTap: () => _add(service),
                  ),
                ),
            ],
          );
        },
      );
    }

    return PullToRefresh(
      onRefresh: _refreshServices,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          MaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('الخدمات للسيارة', 'Services for car'),
                  style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < _cars.length; i++)
                      ChoiceChip(
                        showCheckmark: false,
                        avatar: Icon(
                          _cars[i].locked ? Icons.lock_outline : vehicleIconFor(_cars[i].type),
                          size: 18,
                        ),
                        label: Text(
                          _cars[i].number.text.trim().isEmpty
                              ? tr('السيارة ${i + 1}', 'Car ${i + 1}')
                              : '${i + 1}: ${_cars[i].number.text.trim()}',
                        ),
                        selected: _active == i,
                        onSelected: (_) => setState(() => _active = i),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // فئة السيارة محددة مسبقاً في صفحة العميل: تظهر خدماتها فقط
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.emerald.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.emerald.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(vehicleIconFor(car.type), color: AppColors.emerald),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('خدمات ${car.type.label} فقط', '${car.type.label} services only'),
                          style: TextStyle(color: AppColors.emerald, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                body,
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------- 3. السلة ------------------------------------

  Widget _cartPage(OrderTotals totals) {
    if (_itemCount == 0 && _cars.every((c) => !c.locked)) {
      return PullToRefresh(
        onRefresh: _refreshServices,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            EmptyState(
              icon: Icons.shopping_cart_outlined,
              message: tr('السلة فارغة', 'The cart is empty'),
            ),
            Center(
              child: FilledButton.tonalIcon(
                onPressed: () => _tabs.animateTo(_servicesTab),
                icon: const Icon(Icons.add),
                label: Text(tr('إضافة خدمات', 'Add services')),
              ),
            ),
          ],
        ),
      );
    }
    final paidBefore = widget.order?.paidAmount ?? 0;
    return PullToRefresh(
      onRefresh: _refreshServices,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          MaxWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _cars.length; i++) ...[
                  _carGroup(i),
                  const SizedBox(height: 14),
                ],
                SectionCard(
                  child: Column(
                    children: [
                      _AmountRow(label: tr('المجموع', 'Subtotal'), amount: totals.subtotal),
                      _AmountRow(
                        key: const ValueKey('cart_discount_row'),
                        label: _discount.isNone
                            ? tr('الخصم', 'Discount')
                            : tr(
                                'الخصم (${totals.discount.display})',
                                'Discount (${totals.discount.display})',
                              ),
                        amount: -totals.discountAmount,
                        color: totals.discountAmount > 0 ? AppColors.danger : null,
                        onEdit: () => _editDiscount(totals.subtotal),
                      ),
                      _AmountRow(
                        key: const ValueKey('cart_tax_row'),
                        label: tr(
                          'الضريبة (${Formatters.percent(totals.taxRate)})',
                          'Tax (${Formatters.percent(totals.taxRate)})',
                        ),
                        amount: totals.taxAmount,
                        onEdit: _editTax,
                      ),
                      const Divider(height: 18),
                      _AmountRow(
                        label: tr('الإجمالي', 'Total'),
                        amount: totals.total,
                        emphasized: true,
                      ),
                      if (paidBefore > 0) ...[
                        _AmountRow(
                          label: tr('مدفوع سابقاً', 'Paid so far'),
                          amount: -paidBefore,
                          color: AppColors.emerald,
                        ),
                        _AmountRow(
                          label: tr('المتبقي', 'Remaining'),
                          amount: Formatters.roundMoney(totals.total - paidBefore),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _carGroup(int index) {
    final car = _cars[index];
    final items = _itemsOf(car);
    final number = car.number.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(vehicleIconFor(car.type), color: AppColors.gold, size: 20),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '${tr('السيارة ${index + 1}', 'Car ${index + 1}')}'
                '${number.isEmpty ? '' : ' — $number ${car.code.text.trim()}'} • ${car.type.shortLabel}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
            if (car.locked) Pill(text: tr('مدفوعة ✓', 'Paid ✓'), color: AppColors.emerald),
            const SizedBox(width: 6),
            LtrText(
              Formatters.money(OrderTotals.of(items, 0).subtotal),
              style: TextStyle(color: AppColors.gold, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () {
                setState(() => _active = index);
                _tabs.animateTo(_servicesTab);
              },
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('إضافة خدمات لهذه السيارة', 'Add services for this car')),
            ),
          ),
        for (final item in items) ...[
          _CartLine(
            key: ValueKey('${car.id}_${item.serviceId}'),
            item: item,
            enabled: !car.locked,
            onMinus: () => _changeQuantity(car, item.serviceId, -1),
            onPlus: () => _changeQuantity(car, item.serviceId, 1),
            onRemove: () => _changeQuantity(car, item.serviceId, -(car.cart[item.serviceId] ?? 0)),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  // ---------------------------- الشريط السفلي --------------------------------

  Widget _bottomBar(OrderTotals totals, int count) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        border: Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: SafeArea(
        top: false,
        child: MaxWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: () => _tabs.animateTo(_cartTab),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.shopping_cart_outlined, color: AppColors.textSecondary, size: 20),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          count == 0
                              ? tr('السلة فارغة', 'Cart is empty')
                              : tr(
                                  '${_cars.length} سيارة • $count خدمة',
                                  '${_cars.length} cars • $count services',
                                ),
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                      LtrText(
                        Formatters.money(totals.total),
                        style: TextStyle(
                          color: AppColors.gold,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('save_order_button'),
                      onPressed: _busy ? null : _saveOnly,
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      icon: const Icon(Icons.save_outlined),
                      label: Text(tr('حفظ الطلب', 'Save order')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('pay_order_button'),
                      onPressed: _busy ? null : _saveAndPay,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.payments_outlined),
                      label: Text(tr('دفع', 'Pay')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// اقتراحات العملاء أثناء كتابة الهاتف.
class _SuggestionsBox extends StatelessWidget {
  const _SuggestionsBox({required this.customers, required this.onPick});

  final List<CustomerModel> customers;
  final ValueChanged<CustomerModel> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.emerald.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          for (final c in customers)
            ListTile(
              key: ValueKey('suggest_${c.phone}'),
              dense: true,
              leading: Icon(Icons.history, color: AppColors.emerald),
              title: LtrText(
                PhoneUtils.display(c.phone),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                c.cars.isEmpty
                    ? '-'
                    : c.cars
                          .map((car) => '${car.carDisplay} (${car.vehicleType.shortLabel})')
                          .join('، '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                tr('${c.visits} زيارة', '${c.visits} visits'),
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
              onTap: () => onPick(c),
            ),
        ],
      ),
    );
  }
}

/// يحافظ على حالة الصفحة (التمرير والحقول) عند التنقل بين الصفحات.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// بند في السلة: فئة السيارة + الخدمة + السعر، مع (− العدد +) وزر إزالة.
class _CartLine extends StatelessWidget {
  const _CartLine({
    super.key,
    required this.item,
    required this.onMinus,
    required this.onPlus,
    required this.onRemove,
    this.enabled = true,
  });

  final InvoiceItem item;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onRemove;

  /// السيارة المدفوعة: عرض فقط بدون تعديل.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final type = item.vehicleType;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.emeraldDeep,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(vehicleIconFor(type), color: AppColors.emerald, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (type != null)
                      Text(
                        type.label,
                        style: TextStyle(
                          color: AppColors.emerald,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    Text(
                      item.displayName,
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              if (enabled)
                IconButton(
                  tooltip: tr('إزالة', 'Remove'),
                  onPressed: onRemove,
                  icon: Icon(Icons.close_rounded, color: AppColors.danger),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (enabled) _StepButton(icon: Icons.remove, onTap: onMinus),
                    SizedBox(
                      width: 34,
                      child: Text(
                        '${item.quantity}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                    ),
                    if (enabled) _StepButton(icon: Icons.add, onTap: onPlus),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              LtrText(
                '× ${Formatters.money(item.price)}',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: LtrText(
                  Formatters.money(item.lineTotal),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: AppColors.gold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Icon(icon, size: 20, color: AppColors.emerald),
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    super.key,
    required this.label,
    required this.amount,
    this.emphasized = false,
    this.color,
    this.onEdit,
  });

  final String label;
  final double amount;
  final bool emphasized;
  final Color? color;

  /// قلم التعديل (للخصم والضريبة).
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final valueColor = color ?? (emphasized ? AppColors.gold : AppColors.textSecondary);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: emphasized ? AppColors.textPrimary : (color ?? AppColors.textSecondary),
              fontWeight: emphasized ? FontWeight.w800 : FontWeight.w500,
              fontSize: emphasized ? 17 : 14,
            ),
          ),
          if (onEdit != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: tr('تعديل لهذا الطلب', 'Edit for this order'),
              onPressed: onEdit,
              icon: Icon(Icons.edit_outlined, size: 19, color: AppColors.gold),
            ),
          const Spacer(),
          LtrText(
            amount < 0 ? '- ${Formatters.money(-amount)}' : Formatters.money(amount),
            style: TextStyle(
              color: valueColor,
              fontWeight: emphasized ? FontWeight.w800 : FontWeight.w600,
              fontSize: emphasized ? 21 : 14,
            ),
          ),
        ],
      ),
    );
  }
}

/// بطاقة خدمة: الضغط يضيفها للسلة (لا تبقى محددة — التحكم بالعدد من السلة).
class _ServiceTile extends StatelessWidget {
  const _ServiceTile({
    required this.service,
    required this.price,
    required this.onTap,
    this.quantity = 0,
  });

  /// العدد في سلة السيارة الحالية.
  final int quantity;
  final ServiceModel service;
  final double price;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceHigh,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: AppColors.emerald.withValues(alpha: 0.18),
        child: Container(
          constraints: const BoxConstraints(minHeight: 84),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      service.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    LtrText(
                      Formatters.money(price),
                      style: TextStyle(
                        color: AppColors.gold,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              CircleAvatar(
                radius: 15,
                backgroundColor: AppColors.emerald,
                child: quantity > 0
                    ? Text(
                        '$quantity',
                        style: TextStyle(color: AppColors.onAccent, fontWeight: FontWeight.w800),
                      )
                    : Icon(Icons.add, size: 18, color: AppColors.onAccent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// بطاقة اختيار كبيرة (فئة السيارة / طريقة الدفع).
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.selected,
    required this.icon,
    required this.title,
    required this.onTap,
    this.compact = false,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: compact ? 14 : 18),
          decoration: BoxDecoration(
            color: selected ? AppColors.emerald.withValues(alpha: 0.16) : AppColors.surfaceHigh,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? AppColors.gold : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: compact
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, color: selected ? AppColors.gold : AppColors.textSecondary),
                    const SizedBox(width: 8),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    Icon(
                      icon,
                      size: 34,
                      color: selected ? AppColors.gold : AppColors.textSecondary,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// معلومات العميل المسجل مسبقاً أو تنبيه (عميل جديد).
class CustomerBanner extends StatelessWidget {
  const CustomerBanner({super.key, required this.customer});

  final CustomerModel? customer;

  @override
  Widget build(BuildContext context) {
    final customer = this.customer;
    final isKnown = customer != null;
    final color = isKnown ? AppColors.emerald : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(isKnown ? Icons.how_to_reg : Icons.person_add_alt, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isKnown
                  ? [
                      tr('عميل مسجل', 'Returning customer'),
                      tr('عدد الزيارات: ${customer.visits}', 'Visits: ${customer.visits}'),
                      if (customer.lastVisit != null)
                        tr(
                          'آخر زيارة: ${Formatters.date(customer.lastVisit!)}',
                          'Last visit: ${Formatters.date(customer.lastVisit!)}',
                        ),
                    ].join(' • ')
                  : tr(
                      'عميل جديد — سيُحفظ تلقائياً مع حفظ الطلب',
                      'New customer — saved automatically with the order',
                    ),
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
