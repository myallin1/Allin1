import 'package:flutter/material.dart';

import '../utils/service_request_labels.dart';

/// The one pill used everywhere a service request's status is shown.
/// Label and color come from service_request_labels.dart, so a status
/// reads the same on every screen.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    required this.requestType,
    required this.status,
    this.fontSize = 11,
    super.key,
  });

  final String requestType;
  final String status;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final color = serviceRequestStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              serviceRequestStatusLabel(requestType, status),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown at the top of a tracking screen once a request is cancelled,
/// in place of the progress stepper.
class CancelledRequestBanner extends StatelessWidget {
  const CancelledRequestBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final color = serviceRequestStatusColor('cancelled');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.cancel_rounded, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'This request was cancelled. Nothing more will happen on it.',
              style: TextStyle(
                color: color,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
