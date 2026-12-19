import 'package:flutter/material.dart';

import '../data/sync_client.dart';
import '../state/visit_controller.dart';
import '../widgets/visit_card.dart';
import 'log_visit_screen.dart';

/// Screen 1: Today's logged visits with clear sync status and offline controls.
class TodayVisitsScreen extends StatelessWidget {
  const TodayVisitsScreen({
    super.key,
    required this.controller,
  });

  final VisitController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final todayVisits = controller.todayVisits;
        final unsyncedCount = controller.unsyncedCount;
        final earlierUnsynced = controller.earlierUnsyncedCount;
        final dateLabel = MaterialLocalizations.of(context).formatFullDate(
          DateTime.now(),
        );

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Today's Visits"),
                Text(
                  dateLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Sync now',
                onPressed: controller.isSyncing
                    ? null
                    : () => controller.retryAll(),
                icon: controller.isSyncing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync_rounded),
              ),
            ],
          ),
          body: Column(
            children: [
              _NetworkSimulatorBar(
                mode: controller.networkMode,
                onChanged: controller.setNetworkMode,
              ),
              if (controller.storageError != null)
                _InfoBanner(
                  color: theme.colorScheme.errorContainer,
                  foreground: theme.colorScheme.onErrorContainer,
                  icon: Icons.error_outline_rounded,
                  message: controller.storageError!,
                ),
              _SyncSummaryStrip(
                totalToday: todayVisits.length,
                syncedToday: controller.syncedTodayCount,
                unsyncedTotal: unsyncedCount,
                failedTotal: controller.failedCount,
                isOffline:
                    controller.networkMode == SimulatedNetworkMode.offline,
              ),
              if (earlierUnsynced > 0)
                _InfoBanner(
                  color: const Color(0xFFFEF7E0),
                  foreground: const Color(0xFF8A4B00),
                  icon: Icons.history_rounded,
                  message:
                      '$earlierUnsynced unsynced ${earlierUnsynced == 1 ? 'visit' : 'visits'} from earlier days queued on device.',
                ),
              Expanded(
                child: controller.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                        onRefresh: controller.retryAll,
                        child: todayVisits.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: const [
                                  SizedBox(height: 96),
                                  _EmptyVisitsState(),
                                ],
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.only(
                                  top: 6,
                                  bottom: 96,
                                ),
                                itemCount: todayVisits.length,
                                itemBuilder: (context, index) {
                                  final visit = todayVisits[index];
                                  return VisitCard(
                                    visit: visit,
                                    onRetry: () =>
                                        controller.retryVisit(visit.id),
                                  );
                                },
                              ),
                      ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openLogVisit(context),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Log visit'),
          ),
        );
      },
    );
  }

  Future<void> _openLogVisit(BuildContext context) async {
    final savedShopName = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => LogVisitScreen(controller: controller),
      ),
    );

    if (savedShopName == null || !context.mounted) return;

    final offline = controller.networkMode == SimulatedNetworkMode.offline;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          offline
              ? 'Saved "$savedShopName" on device. Will sync when online.'
              : 'Saved "$savedShopName". Syncing now…',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class _NetworkSimulatorBar extends StatelessWidget {
  const _NetworkSimulatorBar({
    required this.mode,
    required this.onChanged,
  });

  final SimulatedNetworkMode mode;
  final ValueChanged<SimulatedNetworkMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (accent, icon) = switch (mode) {
      SimulatedNetworkMode.online => (
        const Color(0xFF137333),
        Icons.wifi_rounded,
      ),
      SimulatedNetworkMode.flaky => (
        const Color(0xFFB06000),
        Icons.signal_wifi_statusbar_connected_no_internet_4_rounded,
      ),
      SimulatedNetworkMode.offline => (
        const Color(0xFFC5221F),
        Icons.wifi_off_rounded,
      ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                'Simulated signal: ${mode.label}',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '(${mode.description})',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<SimulatedNetworkMode>(
              showSelectedIcon: false,
              segments: SimulatedNetworkMode.values
                  .map(
                    (value) => ButtonSegment<SimulatedNetworkMode>(
                      value: value,
                      label: Text(value.label),
                    ),
                  )
                  .toList(),
              selected: {mode},
              onSelectionChanged: (selection) => onChanged(selection.first),
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncSummaryStrip extends StatelessWidget {
  const _SyncSummaryStrip({
    required this.totalToday,
    required this.syncedToday,
    required this.unsyncedTotal,
    required this.failedTotal,
    required this.isOffline,
  });

  final int totalToday;
  final int syncedToday;
  final int unsyncedTotal;
  final int failedTotal;
  final bool isOffline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusText = unsyncedTotal == 0
        ? 'All visits backed up'
        : isOffline
        ? '$unsyncedTotal saved offline'
        : failedTotal > 0
        ? '$failedTotal need retry'
        : '$unsyncedTotal syncing soon';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          _MetricChip(label: 'Today', value: '$totalToday'),
          const SizedBox(width: 8),
          _MetricChip(label: 'Synced', value: '$syncedToday'),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              statusText,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: unsyncedTotal == 0
                    ? const Color(0xFF137333)
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$label: $value',
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({
    required this.color,
    required this.foreground,
    required this.icon,
    required this.message,
  });

  final Color color;
  final Color foreground;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: foreground,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyVisitsState extends StatelessWidget {
  const _EmptyVisitsState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          Icon(
            Icons.storefront_outlined,
            size: 56,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(
            'No visits logged yet today',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tap "Log visit" to record a shop visit. Everything is saved on your phone first, even with no signal.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
