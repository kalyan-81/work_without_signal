import 'package:flutter/material.dart';

import '../models/visit.dart';

/// High-contrast badge communicating each visit's current sync state.
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({
    super.key,
    required this.status,
    this.attempts = 0,
  });

  final SyncStatus status;
  final int attempts;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, icon, label) = switch (status) {
      SyncStatus.synced => (
        const Color(0xFFE6F4EA),
        const Color(0xFF137333),
        Icons.cloud_done_rounded,
        'Synced',
      ),
      SyncStatus.syncing => (
        const Color(0xFFE8F0FE),
        const Color(0xFF1967D2),
        Icons.sync_rounded,
        'Syncing',
      ),
      SyncStatus.pending => (
        const Color(0xFFFEF7E0),
        const Color(0xFFB06000),
        Icons.cloud_queue_rounded,
        attempts > 0 ? 'Retrying ($attempts)' : 'Pending',
      ),
      SyncStatus.failed => (
        const Color(0xFFFCE8E6),
        const Color(0xFFC5221F),
        Icons.cloud_off_rounded,
        'Not synced',
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status == SyncStatus.syncing)
            SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: foreground,
              ),
            )
          else
            Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}
