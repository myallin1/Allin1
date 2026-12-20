// ================================================================
// signature_checkout_sheet.dart — 1-Tap Checkout for Signature Mobiles
// ================================================================
// Supports:
// - Doorstep Express Delivery by Hero Rider vs Store Pickup at NJ Tech
// - Name, Phone & Address autofill
// - UPI (PhonePe / GPay) / COD / Store Pay selection
// - Direct order placement & instant tracking transition
// ================================================================

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/signature_mobile_models.dart';
import '../../services/auth_prompt_service.dart';
import '../../services/auth_service.dart';
import '../../services/signature_mobile_service.dart';
import '../../services/city_service.dart';
import '../../config/city_config.dart';
import '../../services/used_phone_valuation.dart' show formatRupees;
import '../../services/theme_context_extensions.dart';
import 'sell_your_phone_sheet.dart';
import 'signature_order_tracking_sheet.dart';
import 'signature_product_photo.dart';
import 'mobile_theme.dart';
import '../phonepe_checkout_screen.dart';

const Color _bg = kMobTint;
const Color _surface = kMobSurface;
const Color _card = kMobSurface;
// _card turned white in the light theme, so borders need their own colour.
const Color _border = kMobBorder;
const Color _pink = kMobPink;
const Color _green = kMobGreen;
const Color _gold = kMobGold;
const Color _text = kMobText;
const Color _muted = kMobMuted;

class SignatureCheckoutSheet extends StatefulWidget {
  final SignatureProduct product;

  const SignatureCheckoutSheet({super.key, required this.product});

  static void show(BuildContext context, {required SignatureProduct product}) {
    if (!product.inStock || product.stockCount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('This product is currently out of stock.')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SignatureCheckoutSheet(product: product),
    );
  }

  @override
  State<SignatureCheckoutSheet> createState() => _SignatureCheckoutSheetState();
}

class _SignatureCheckoutSheetState extends State<SignatureCheckoutSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final TextEditingController _promoController = TextEditingController();

  SignaturePromoCode? _promo;
  String? _promoError;
  bool _checkingPromo = false;

  SignatureDeliveryMode _deliveryMode = SignatureDeliveryMode.doorstep;
  String _paymentMethod = 'upi';
  int _quantity = 1;
  bool _isPlacing = false;
  bool _authInProgress = false;
  String? _checkoutOrderId;

  /// The customer's evaluated trade-in, once they have run the wizard
  /// from this sheet. Null until they do.
  ExchangeQuote? _exchangeQuote;
  String? _exchangeVerificationStatus;

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    _nameController.text = user?.displayName ?? '';
    _phoneController.text = user?.phoneNumber ?? '';
    // Left empty on purpose: a prefilled "Erode, Tamil Nadu" passed
    // validation and sent the hero a city instead of an address.
    _prefillPhone();
  }

  Future<void> _prefillPhone() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _phoneController.text.isNotEmpty) return;
    try {
      final phone = await AuthService().resolveCustomerPhone(user);
      if (mounted && phone.isNotEmpty && _phoneController.text.isEmpty) {
        _phoneController.text = phone;
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _promoController.dispose();
    super.dispose();
  }

  double get _subtotal => widget.product.price * _quantity;
  double get _deliveryFee =>
      (_deliveryMode == SignatureDeliveryMode.storePickup || _subtotal >= 2000)
          ? 0.0
          : 49.0;

  /// Re-validated on every build, so changing the quantity below a code's
  /// minimum drops the discount instead of keeping a stale one.
  double get _discount {
    final p = _promo;
    if (p == null || p.rejectReason(_subtotal, product: widget.product) != null)
      return 0;
    return p.discountFor(_subtotal);
  }

  /// Trade-in credit applied to this order. Capped at what is left of the
  /// order (so a credit can never push the payable amount below zero) and
  /// pinned to the estimate's FLOOR, never its top — the shop confirms the
  /// real value only when it inspects the phone, so the guaranteed number
  /// is the one that may reduce what the customer owes today.
  double get _exchangeCredit {
    final q = _exchangeQuote;
    if (q == null ||
        q.minValue <= 0 ||
        _exchangeVerificationStatus != 'verified') {
      return 0;
    }
    final payable = _subtotal - _discount + _deliveryFee;
    final credit = q.minValue.toDouble();
    if (payable <= 0) return 0;
    return credit > payable ? payable : credit;
  }

  double get _totalAmount =>
      _subtotal - _discount + _deliveryFee - _exchangeCredit;

  /// Runs the sell/exchange wizard in quote mode and keeps the result on
  /// this sheet, so the value is applied to the order the customer is
  /// standing in rather than only sent to the shop as an enquiry.
  Future<void> _pickExchangePhone() async {
    final quote = await showSellYourPhoneSheet(
      context,
      initialExchange: true,
      returnQuote: true,
    );
    if (quote == null || !mounted) return;
    if (quote.minValue <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'We could not price that model automatically — '
            'our team will quote it after inspection.',
          ),
        ),
      );
      return;
    }
    setState(() {
      _exchangeQuote = quote;
      _exchangeVerificationStatus = 'pending_ceir';
    });
  }

  Future<String?> _refreshExchangeVerification() async {
    final requestId = _exchangeQuote?.requestId;
    if (requestId == null || requestId.isEmpty) return null;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('service_requests')
          .doc(requestId)
          .get(const GetOptions(source: Source.server));
      final details = snapshot.data()?['details'];
      final status =
          details is Map ? details['imeiVerificationStatus'] as String? : null;
      if (mounted && status != null) {
        setState(() => _exchangeVerificationStatus = status);
      }
      return status;
    } catch (_) {
      return null;
    }
  }

  Future<void> _applyPromo() async {
    final code = _promoController.text.trim().toUpperCase();
    if (code.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _checkingPromo = true;
      _promoError = null;
    });
    try {
      final promo = await SignatureMobileService.instance.lookupPromo(code);
      if (!mounted) return;
      final reason = promo == null
          ? 'This code is not valid'
          : promo.rejectReason(_subtotal, product: widget.product);
      setState(() {
        _promo = reason == null ? promo : null;
        _promoError = reason;
      });
    } catch (_) {
      if (mounted)
        setState(() => _promoError = 'Could not check the code. Try again.');
    } finally {
      if (mounted) setState(() => _checkingPromo = false);
    }
  }

  void _removePromo() => setState(() {
        _promo = null;
        _promoError = null;
        _promoController.clear();
      });

  Future<void> _placeOrder() async {
    if (_isPlacing || _authInProgress) return;
    if (!widget.product.inStock || _quantity > widget.product.stockCount) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Requested quantity is not available.')),
      );
      return;
    }
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final address = _addressController.text.trim();

    if (name.isEmpty || phone.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your name and a valid phone number.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_deliveryMode == SignatureDeliveryMode.doorstep && address.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your delivery address.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_exchangeQuote != null) {
      final status = await _refreshExchangeVerification();
      if (status != 'verified') {
        final message = status == 'rejected'
            ? 'Exchange rejected after CEIR/KYM check. Remove it to continue.'
            : 'Exchange is awaiting CEIR/KYM approval. Try again after admin verification.';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message), backgroundColor: Colors.orange),
          );
        }
        return;
      }
    }

    // Guests are anonymous; the order doc and the hero-delivery request
    // both require a real account, and the delivery failure was being
    // swallowed — the order saved with no hero ever dispatched.
    _authInProgress = true;
    bool authenticated;
    try {
      authenticated =
          await requireRealAuth(context, reason: 'Sign in to place your order');
    } finally {
      _authInProgress = false;
    }
    if (!authenticated) {
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !mounted) return;

    setState(() => _isPlacing = true);

    try {
      final customerId = user.uid;

      final item = SignatureOrderItem(
        productId: widget.product.id,
        productName: widget.product.name,
        brand: widget.product.brand,
        price: widget.product.price,
        quantity: _quantity,
        storage: widget.product.storage,
        color: widget.product.color,
        imageUrl: widget.product.imageUrl,
      );

      final retryExistingOrder = _checkoutOrderId != null;
      final currentCity = await CityService.getCurrentCity();
      final order = await SignatureMobileService.instance.placeOrder(
        clientOrderId: _checkoutOrderId ??=
            SignatureMobileService.instance.reserveOrderId(),
        checkExistingOrder: retryExistingOrder,
        customerId: customerId,
        customerName: name,
        customerPhone: phone,
        items: [item],
        deliveryFee: _deliveryFee,
        deliveryMode: _deliveryMode,
        city: currentCity,
        deliveryAddress: _deliveryMode == SignatureDeliveryMode.storePickup
            ? 'NJ Tech Service Center, ${cityLabelFor(currentCity)} (Self-Pickup)'
            : address,
        paymentMethod: _paymentMethod,
        promoCode: _discount > 0 ? _promo?.code : null,
        discount: _discount,
        // The evaluated trade-in, recorded on the order so the shop sees
        // exactly what was promised before collecting payment.
        exchangeCredit: _exchangeCredit,
        exchangeDevice: _exchangeQuote?.deviceLabel,
        exchangeEstimateMax: _exchangeQuote?.maxValue,
        exchangeRequestId: _exchangeQuote?.requestId,
        exchangeVerificationStatus: _exchangeVerificationStatus,
        // No payment gateway runs here, so nothing is paid yet — every
        // method is collected on delivery / at the counter.
        paymentStatus: 'pending',
      );

      if (!mounted) return;
      if (_paymentMethod == 'upi' && order.totalAmount > 0) {
        final paid = await Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => PhonePeCheckoutScreen(
              requestId: order.orderId,
              amount: order.totalAmount,
              collection: 'signature_orders',
            ),
          ),
        );
        if (!mounted) return;
        if (paid != true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Order saved, but payment is still pending. You can retry from order tracking.',
              ),
              backgroundColor: Colors.orange,
            ),
          );
        }
      }
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      navigator.pop();
      SignatureOrderTrackingSheet.show(navigator.context,
          orderId: order.orderId);

      messenger.showSnackBar(
        const SnackBar(
          content: Text('Order placed with Signature Allin1!'),
          backgroundColor: _green,
        ),
      );
    } on SignatureOrderDispatchException catch (e) {
      if (!mounted) return;
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      navigator.pop();
      SignatureOrderTrackingSheet.show(navigator.context,
          orderId: e.order.orderId);
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
              'Order saved, but delivery dispatch needs staff attention. Track your order or contact the store.'),
          backgroundColor: kMobRed,
          duration: Duration(seconds: 8),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Failed to place order: $e'),
            backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isPlacing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Container(
      height: media.size.height * 0.9,
      decoration: BoxDecoration(
        color: context.colors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          // Drag Handle & Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: _muted.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: _pink.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shopping_bag_rounded,
                          color: _pink, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Checkout · Signature Allin1',
                            style: GoogleFonts.outfit(
                              color: _text,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'NJ Tech Verified Storefront',
                            style: GoogleFonts.inter(
                                color: _green,
                                fontSize: 11,
                                fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: _muted),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const Divider(color: _border, height: 1),

          // Scrollable form with a keyboard-aware viewport.
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                20 + media.viewInsets.bottom,
              ),
              children: [
                // Product Summary Card
                _buildProductItemCard(),

                const SizedBox(height: 18),

                if (widget.product.category == SignatureCategory.newMobile ||
                    widget.product.category ==
                        SignatureCategory.usedMobile) ...[
                  _buildExchangeCard(),
                  const SizedBox(height: 18),
                ],

                // Delivery Mode Selection
                _buildDeliveryModeSelector(),

                const SizedBox(height: 18),

                // Customer Info Fields
                _buildCustomerInfoFields(),

                const SizedBox(height: 18),

                // Payment Method Selector
                _buildPaymentMethodSelector(),

                const SizedBox(height: 18),

                _buildPromoField(),

                const SizedBox(height: 18),

                // Bill Breakdown Card
                _buildBillSummaryCard(),

                const SizedBox(height: 24),
              ],
            ),
          ),

          // Bottom Place Order Bar
          _buildBottomAction(),
        ],
      ),
    );
  }

  Widget _buildProductItemCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 60,
              height: 60,
              color: _card,
              child: SignatureProductPhoto(
                widget.product.imageUrl,
                fit: BoxFit.cover,
                fallbackAsset: SignatureProductPhoto.fallbackAssetFor(
                  widget.product,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.product.name,
                  style: GoogleFonts.inter(
                    color: _text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${widget.product.condition} • ${widget.product.warrantyText}',
                  style: GoogleFonts.inter(color: _muted, fontSize: 11),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      '₹${widget.product.price.toStringAsFixed(0)}',
                      style: GoogleFonts.outfit(
                        color: _green,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    // Quantity Controller
                    Container(
                      decoration: BoxDecoration(
                        color: _card,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove,
                                color: _muted, size: 16),
                            onPressed: !_isPlacing && _quantity > 1
                                ? () => setState(() => _quantity--)
                                : null,
                            constraints: const BoxConstraints(
                                minWidth: 28, minHeight: 28),
                            padding: EdgeInsets.zero,
                          ),
                          Text('$_quantity',
                              style: GoogleFonts.inter(
                                  color: _text, fontWeight: FontWeight.w700)),
                          IconButton(
                            icon: const Icon(Icons.add, color: _text, size: 16),
                            onPressed: !_isPlacing &&
                                    _quantity < widget.product.stockCount
                                ? () => setState(() => _quantity++)
                                : null,
                            constraints: const BoxConstraints(
                                minWidth: 28, minHeight: 28),
                            padding: EdgeInsets.zero,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExchangeCard() {
    final q = _exchangeQuote;
    final applied = q != null && q.minValue > 0;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: _isPlacing ? null : _pickExchangePhone,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: applied
                ? _green.withValues(alpha: 0.6)
                : _pink.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: (applied ? _green : _pink).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                applied ? Icons.check_circle_rounded : Icons.swap_horiz_rounded,
                color: applied ? _green : _pink,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    applied
                        ? 'Exchange applied — ${formatRupees(q.minValue)} off'
                        : 'Have an old phone? Exchange it',
                    style: GoogleFonts.outfit(
                      color: applied ? _green : _text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    applied
                        ? '${q.deviceLabel} • up to '
                            '${formatRupees(q.maxValue)} after inspection. '
                            'Tap to change.'
                        : 'See its exchange value instantly and take it straight '
                            'off this order.',
                    style: GoogleFonts.outfit(color: _muted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            if (applied)
              IconButton(
                icon: const Icon(Icons.close_rounded, color: _muted, size: 18),
                tooltip: 'Remove exchange value',
                onPressed: _isPlacing
                    ? null
                    : () => setState(() => _exchangeQuote = null),
              )
            else
              const Icon(Icons.chevron_right_rounded, color: _pink),
          ],
        ),
      ),
    );
  }

  Widget _buildDeliveryModeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Delivery Method',
          style: GoogleFonts.outfit(
              color: _text, fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () => setState(
                    () => _deliveryMode = SignatureDeliveryMode.doorstep),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _deliveryMode == SignatureDeliveryMode.doorstep
                        ? _pink.withValues(alpha: 0.15)
                        : _surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _deliveryMode == SignatureDeliveryMode.doorstep
                          ? _pink
                          : _card,
                    ),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.delivery_dining_rounded,
                          color: _pink, size: 24),
                      const SizedBox(height: 6),
                      Text('🛵 Doorstep',
                          style: GoogleFonts.inter(
                              color: _text,
                              fontWeight: FontWeight.w700,
                              fontSize: 12)),
                      Text('Hero Express Rider',
                          style:
                              GoogleFonts.inter(color: _muted, fontSize: 10)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(
                    () => _deliveryMode = SignatureDeliveryMode.storePickup),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _deliveryMode == SignatureDeliveryMode.storePickup
                        ? _pink.withValues(alpha: 0.15)
                        : _surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _deliveryMode == SignatureDeliveryMode.storePickup
                          ? _pink
                          : _card,
                    ),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.storefront_rounded,
                          color: _gold, size: 24),
                      const SizedBox(height: 6),
                      Text('🏬 Store Pickup',
                          style: GoogleFonts.inter(
                              color: _text,
                              fontWeight: FontWeight.w700,
                              fontSize: 12)),
                      Text('NJ Tech Center (Free)',
                          style:
                              GoogleFonts.inter(color: _muted, fontSize: 10)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCustomerInfoFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Contact & Location',
          style: GoogleFonts.outfit(
              color: _text, fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _nameController,
          style: GoogleFonts.inter(color: _text, fontSize: 13),
          decoration: InputDecoration(
            labelText: 'Full Name',
            labelStyle: GoogleFonts.inter(color: _muted, fontSize: 12),
            filled: true,
            fillColor: _surface,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none),
            prefixIcon:
                const Icon(Icons.person_rounded, color: _muted, size: 18),
            contentPadding: const EdgeInsets.all(12),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          style: GoogleFonts.inter(color: _text, fontSize: 13),
          decoration: InputDecoration(
            labelText: 'Phone Number',
            labelStyle: GoogleFonts.inter(color: _muted, fontSize: 12),
            filled: true,
            fillColor: _surface,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none),
            prefixIcon:
                const Icon(Icons.phone_rounded, color: _muted, size: 18),
            contentPadding: const EdgeInsets.all(12),
          ),
        ),
        if (_deliveryMode == SignatureDeliveryMode.doorstep) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _addressController,
            maxLines: 2,
            style: GoogleFonts.inter(color: _text, fontSize: 13),
            decoration: InputDecoration(
              labelText: 'Delivery Address in Erode',
              labelStyle: GoogleFonts.inter(color: _muted, fontSize: 12),
              filled: true,
              fillColor: _surface,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
              prefixIcon:
                  const Icon(Icons.location_on_rounded, color: _pink, size: 18),
              contentPadding: const EdgeInsets.all(12),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPaymentMethodSelector() {
    final options = [
      {
        'id': 'upi',
        'label': 'UPI on Delivery (PhonePe / GPay)',
        'icon': Icons.account_balance_wallet_rounded,
        'color': _green
      },
      {
        'id': 'cod',
        'label': 'Cash / Card on Delivery',
        'icon': Icons.payments_rounded,
        'color': _gold
      },
      {
        'id': 'store_pay',
        'label': 'Pay at NJ Tech Counter',
        'icon': Icons.store_rounded,
        'color': _pink
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Payment Option',
          style: GoogleFonts.outfit(
              color: _text, fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        ...options.map((opt) {
          final isSelected = _paymentMethod == opt['id'];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: _surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: isSelected ? _pink : _card),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () =>
                    setState(() => _paymentMethod = opt['id'] as String),
                leading:
                    Icon(opt['icon'] as IconData, color: opt['color'] as Color),
                title: Text(
                  opt['label'] as String,
                  style: GoogleFonts.inter(
                    color: _text,
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                trailing: Icon(
                  isSelected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: isSelected ? _pink : _muted,
                  size: 20,
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPromoField() {
    final applied = _promo != null && _discount > 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: applied ? _green : _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_offer_rounded, color: _pink, size: 18),
              const SizedBox(width: 8),
              Text(
                'Promo code',
                style: GoogleFonts.outfit(
                  color: _text,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (applied)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_promo!.code} applied — you save ₹${_discount.toStringAsFixed(0)}',
                    style: GoogleFonts.outfit(
                      color: _green,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _removePromo,
                  child:
                      Text('Remove', style: GoogleFonts.outfit(color: _muted)),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promoController,
                    textCapitalization: TextCapitalization.characters,
                    style: GoogleFonts.outfit(
                      color: _text,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Enter code',
                      hintStyle: GoogleFonts.outfit(color: _muted),
                      isDense: true,
                      filled: true,
                      fillColor: _card,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _border),
                      ),
                    ),
                    onSubmitted: (_) => _applyPromo(),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 92,
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _checkingPromo ? null : _applyPromo,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _pink,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _checkingPromo
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : Text('Apply',
                            style: GoogleFonts.outfit(
                                fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          if (_promoError != null) ...[
            const SizedBox(height: 8),
            Text(
              _promoError!,
              style: GoogleFonts.outfit(color: Colors.red, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBillSummaryCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Items Subtotal',
                  style: GoogleFonts.inter(color: _muted, fontSize: 12)),
              Text('₹${_subtotal.toStringAsFixed(0)}',
                  style: GoogleFonts.inter(color: _text, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Delivery Fee',
                  style: GoogleFonts.inter(color: _muted, fontSize: 12)),
              Text(
                _deliveryFee == 0
                    ? 'FREE'
                    : '₹${_deliveryFee.toStringAsFixed(0)}',
                style: GoogleFonts.inter(
                  color: _deliveryFee == 0 ? _green : _text,
                  fontWeight:
                      _deliveryFee == 0 ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          if (_discount > 0) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Promo (${_promo!.code})',
                    style: GoogleFonts.inter(color: _green, fontSize: 12)),
                Text('- ₹${_discount.toStringAsFixed(0)}',
                    style: GoogleFonts.inter(
                        color: _green,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ],
          if (_exchangeCredit > 0) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Exchange (${_exchangeQuote!.deviceLabel})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(color: _green, fontSize: 12),
                  ),
                ),
                Text('- ₹${_exchangeCredit.toStringAsFixed(0)}',
                    style: GoogleFonts.inter(
                        color: _green,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ],
          const Divider(color: _border, height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total Payable',
                  style: GoogleFonts.outfit(
                      color: _text, fontSize: 15, fontWeight: FontWeight.w700)),
              Text(
                '₹${_totalAmount.toStringAsFixed(0)}',
                style: GoogleFonts.outfit(
                    color: _green, fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBottomAction() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: _surface,
        border: Border(top: BorderSide(color: _border)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton(
          onPressed: _isPlacing ? null : _placeOrder,
          style: ElevatedButton.styleFrom(
            backgroundColor: _pink,
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          child: _isPlacing
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.4, color: Colors.white),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.verified_rounded, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Place Order • ₹${_totalAmount.toStringAsFixed(0)}',
                      style: GoogleFonts.inter(
                          fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
