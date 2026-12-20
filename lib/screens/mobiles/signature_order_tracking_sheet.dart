// ================================================================
// signature_order_tracking_sheet.dart — Live Order Tracking for Signature Mobiles
// ================================================================
// Shows live order status stepper, rider dispatch information,
// and 1-tap post-delivery review trigger.
// ================================================================

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/signature_mobile_models.dart';
import '../../services/signature_mobile_service.dart';
import '../../services/theme_context_extensions.dart';
import 'signature_feedback_dialog.dart';
import 'mobile_theme.dart';

const Color _green = kMobGreen;
const Color _gold = kMobGold;

class SignatureOrderTrackingSheet extends StatefulWidget {
  final String orderId;

  const SignatureOrderTrackingSheet({super.key, required this.orderId});

  static void show(BuildContext context, {required String orderId}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SignatureOrderTrackingSheet(orderId: orderId),
    );
  }

  @override
  State<SignatureOrderTrackingSheet> createState() =>
      _SignatureOrderTrackingSheetState();
}

class _SignatureOrderTrackingSheetState
    extends State<SignatureOrderTrackingSheet> {
  late Stream<SignatureOrder?> _orderStream;

  @override
  void initState() {
    super.initState();
    _orderStream = SignatureMobileService.instance.streamOrder(widget.orderId);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: context.colors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: StreamBuilder<SignatureOrder?>(
        stream: _orderStream,
        builder: (context, snapshot) {
          final order = snapshot.data;
          if (snapshot.hasError ||
              (snapshot.connectionState != ConnectionState.waiting &&
                  order == null)) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.receipt_long_outlined,
                        color: context.colors.mutedText, size: 36),
                    const SizedBox(height: 12),
                    Text(
                        snapshot.hasError
                            ? 'Could not load this order. Please reopen tracking to retry.'
                            : 'This order is not available.',
                        textAlign: TextAlign.center),
                    TextButton(
                      onPressed: () => setState(() => _orderStream =
                          SignatureMobileService.instance
                              .streamOrder(widget.orderId)),
                      child: const Text('Retry'),
                    ),
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Close')),
                  ],
                ),
              ),
            );
          }
          if (order == null) {
            return Center(
              child: CircularProgressIndicator(color: context.colors.accent),
            );
          }

          return Column(
            children: [
              // Header Drag Handle & Title
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.colors.mutedText.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: context.colors.accent.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.local_shipping_rounded,
                              color: context.colors.accent, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Order Tracking',
                                style: GoogleFonts.outfit(
                                  color: context.colors.text,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'ID: ${order.orderId}',
                                style: GoogleFonts.outfit(
                                    color: context.colors.mutedText, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close_rounded,
                              color: context.colors.mutedText),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              Divider(color: context.colors.border, height: 1),

              // Body Content
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    // Status Stepper Card
                    _buildStatusStepper(order),

                    const SizedBox(height: 18),

                    // Order Items Card
                    _buildItemsCard(order),

                    const SizedBox(height: 18),

                    // Delivery & Payment Info
                    _buildDeliveryInfoCard(order),

                    const SizedBox(height: 20),

                    // Review & Feedback Button if Delivered
                    if (order.status == SignatureOrderStatus.delivered) ...[
                      if (order.rating != null)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: context.colors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                                color: _green.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.star_rounded,
                                  color: _gold, size: 24),
                              const SizedBox(width: 8),
                              Text(
                                'Rated ${order.rating}/5 Stars',
                                style: GoogleFonts.outfit(
                                    color: context.colors.text,
                                    fontWeight: FontWeight.w700,),
                              ),
                              const Spacer(),
                              const Icon(Icons.check_circle_rounded,
                                  color: _green, size: 18),
                            ],
                          ),
                        )
                      else
                        ElevatedButton.icon(
                          onPressed: () {
                            SignatureFeedbackDialog.show(
                              context,
                              orderId: order.orderId,
                              productName: order.items.isNotEmpty
                                  ? order.items.first.productName
                                  : 'Signature Mobile',
                            );
                          },
                          icon: const Icon(Icons.rate_review_rounded,
                              color: Colors.white),
                          label: Text(
                            'Leave 5-Star Feedback',
                            style: GoogleFonts.outfit(
                                fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: context.colors.accent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStatusStepper(SignatureOrder order) {
    int currentStep = 0;
    switch (order.status) {
      case SignatureOrderStatus.placed:
        currentStep = 1;
        break;
      case SignatureOrderStatus.confirmed:
        currentStep = 2;
        break;
      case SignatureOrderStatus.dispatched:
        currentStep = 3;
        break;
      case SignatureOrderStatus.delivered:
        currentStep = 4;
        break;
      case SignatureOrderStatus.cancelled:
        currentStep = 0;
        break;
    }

    final steps = [
      {'title': 'Order Placed', 'sub': 'Received by NJ Tech Signature Hub'},
      {'title': 'Quality Verified', 'sub': 'Packed with warranty certificate'},
      {'title': 'Out for Delivery', 'sub': 'Assigned to Hero Rider'},
      {'title': 'Delivered', 'sub': 'Successfully handed over'},
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Order Progress',
            style: GoogleFonts.outfit(
                color: context.colors.text,
                fontSize: 14,
                fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          for (int i = 0; i < steps.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: (i + 1) <= currentStep
                            ? _green
                            : context.colors.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: (i + 1) <= currentStep
                              ? _green
                              : context.colors.mutedText.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Center(
                        child: (i + 1) <= currentStep
                            ? const Icon(Icons.check_rounded,
                                color: Colors.black, size: 14)
                            : Text('${i + 1}',
                                style: GoogleFonts.outfit(
                                    color: context.colors.mutedText, fontSize: 10)),
                      ),
                    ),
                    if (i < steps.length - 1)
                      Container(
                        width: 2,
                        height: 28,
                        color: (i + 1) < currentStep
                            ? _green
                            : context.colors.surface,
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        steps[i]['title']!,
                        style: GoogleFonts.outfit(
                          color: (i + 1) <= currentStep
                              ? context.colors.text
                              : context.colors.mutedText,
                          fontSize: 13,
                          fontWeight: (i + 1) <= currentStep
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      Text(
                        steps[i]['sub']!,
                        style: GoogleFonts.outfit(
                            color: context.colors.mutedText, fontSize: 11),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildItemsCard(SignatureOrder order) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Purchased Items (${order.items.length})',
            style: GoogleFonts.outfit(
                color: context.colors.text,
                fontSize: 14,
                fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          ...order.items.map((item) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: context.colors.surface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.phone_android_rounded,
                        color: context.colors.accent, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.productName,
                          style: GoogleFonts.outfit(
                            color: context.colors.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${item.brand} • Qty: ${item.quantity}',
                          style: GoogleFonts.outfit(
                              color: context.colors.mutedText, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '₹${item.total.toStringAsFixed(0)}',
                    style: GoogleFonts.outfit(
                      color: context.colors.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildDeliveryInfoCard(SignatureOrder order) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                order.deliveryMode == SignatureDeliveryMode.storePickup
                    ? Icons.storefront_rounded
                    : Icons.home_rounded,
                color: _gold,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                order.deliveryMode == SignatureDeliveryMode.storePickup
                    ? 'Store Self-Pickup'
                    : 'Doorstep Delivery',
                style: GoogleFonts.outfit(
                    color: context.colors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            order.deliveryAddress.isEmpty
                ? 'NJ Tech Service & Gadget Flagship, Erode'
                : order.deliveryAddress,
            style: GoogleFonts.outfit(
                color: context.colors.mutedText, fontSize: 12),
          ),
          Divider(color: context.colors.border, height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total Amount Paid',
                  style: GoogleFonts.outfit(
                      color: context.colors.mutedText, fontSize: 13)),
              Text(
                '₹${order.totalAmount.toStringAsFixed(0)}',
                style: GoogleFonts.outfit(
                    color: _green, fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
