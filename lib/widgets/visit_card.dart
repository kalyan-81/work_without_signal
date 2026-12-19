import 'dart:io';

import 'package:flutter/material.dart';

import '../models/visit.dart';
import 'sync_status_badge.dart';

/// Card presenting one logged shop visit with sync status and optional photo.
class VisitCard extends StatelessWidget {
  const VisitCard({
    super.key,
    required this.visit,
    required this.onRetry,
  });

  final Visit visit;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final timeLabel = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(visit.createdAt.toLocal()),
    );
    final hasPhoto =
        visit.photoPath != null && visit.photoPath!.isNotEmpty;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      elevation: 0,
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        visit.shopName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${visit.outcome.label} · $timeLabel',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SyncStatusBadge(
                  status: visit.syncStatus,
                  attempts: visit.syncAttempts,
                ),
              ],
            ),
            if (visit.note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                visit.note,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                  height: 1.35,
                ),
              ),
            ],
            if (hasPhoto) ...[
              const SizedBox(height: 10),
              _PhotoThumbnail(
                photoPath: visit.photoPath!,
                shopName: visit.shopName,
              ),
            ],
            if (visit.syncStatus == SyncStatus.failed ||
                (visit.syncStatus == SyncStatus.pending &&
                    visit.lastError != null)) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.6,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        visit.lastError ?? 'Waiting to sync.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (visit.syncStatus == SyncStatus.failed) ...[
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: onRetry,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Retry'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PhotoThumbnail extends StatelessWidget {
  const _PhotoThumbnail({
    required this.photoPath,
    required this.shopName,
  });

  final String photoPath;
  final String shopName;

  @override
  Widget build(BuildContext context) {
    final file = File(photoPath);
    if (!file.existsSync()) {
      return const Row(
        children: [
          Icon(Icons.broken_image_outlined, size: 16, color: Colors.grey),
          SizedBox(width: 6),
          Text(
            'Shop photo unavailable on device',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      );
    }

    return GestureDetector(
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppBar(
                title: Text(shopName),
                automaticallyImplyLeading: false,
                actions: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              InteractiveViewer(
                child: Image.file(file, fit: BoxFit.contain),
              ),
            ],
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(
          file,
          height: 112,
          width: double.infinity,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}
