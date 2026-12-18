import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/visit.dart';
import '../services/sync_endpoint.dart';
import '../services/visit_sync_controller.dart';
import '../widgets/sync_status_badge.dart';
import 'log_visit_screen.dart';

/// Primary screen displaying today's logged shop visits, network signal toggle,
/// and per-visit sync status with manual and automatic retry controls.
class TodayVisitsScreen extends StatelessWidget {
  const TodayVisitsScreen({super.key, required this.controller});

  final VisitSyncController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final visits = controller.todayVisits;
        final waitingCount = controller.pendingTodayCount;

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text("Today's Visits"),
                Text(
                  _formatFullDate(DateTime.now()),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.white70,
                      ),
                ),
              ],
            ),
            actions: <Widget>[
              if (waitingCount > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextButton.icon(
                    onPressed: controller.isSyncing
                        ? null
                        : () => controller.retryAllNow(),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: Text(controller.isSyncing ? 'Syncing' : 'Sync Now'),
                  ),
                ),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: !controller.isInitialized
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      children: <Widget>[
                        _SignalAndSummaryPanel(controller: controller),
                        Expanded(
                          child: visits.isEmpty
                              ? _EmptyVisitsView(
                                  onLogVisit: () => _openLogVisit(context),
                                  onLoadSamples: () => _seedSamples(context),
                                )
                              : ListView.separated(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 8, 16, 96),
                                  itemCount: visits.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 12),
                                  itemBuilder: (context, index) {
                                    final visit = visits[index];
                                    return _VisitCard(
                                      visit: visit,
                                      onRetry: () =>
                                          controller.retryVisit(visit.id),
                                      onTapPhoto: visit.photoBase64 == null
                                          ? null
                                          : () => _showPhotoDialog(
                                                context,
                                                visit,
                                              ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openLogVisit(context),
            icon: const Icon(Icons.add_business_rounded),
            label: const Text('Log Visit'),
          ),
        );
      },
    );
  }

  Future<void> _openLogVisit(BuildContext context) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => LogVisitScreen(controller: controller),
      ),
    );
  }

  Future<void> _seedSamples(BuildContext context) async {
    await controller.addVisit(
      shopName: 'Lakshmi General Store',
      outcome: VisitOutcome.orderPlaced,
      note: 'Restocked 4 cartons of cooking oil; requested display stand.',
    );
    await controller.addVisit(
      shopName: 'Metro Corner Mart',
      outcome: VisitOutcome.followUp,
      note: 'Owner out until 4 PM — check back on evening route.',
    );
  }

  void _showPhotoDialog(BuildContext context, Visit visit) {
    final Uint8List bytes = base64Decode(visit.photoBase64!);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppBar(
              title: Text(visit.shopName),
              automaticallyImplyLeading: false,
              actions: <Widget>[
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatFullDate(DateTime date) {
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const weekdays = <String>[
      'Mon',
      'Tue',
      'Wed',
      'Thu',
      'Fri',
      'Sat',
      'Sun',
    ];
    final local = date.toLocal();
    return '${weekdays[local.weekday - 1]}, ${months[local.month - 1]} ${local.day}';
  }
}

class _SignalAndSummaryPanel extends StatelessWidget {
  const _SignalAndSummaryPanel({required this.controller});

  final VisitSyncController controller;

  @override
  Widget build(BuildContext context) {
    final condition = controller.networkCondition;
    final total = controller.todayVisits.length;
    final synced = controller.syncedTodayCount;
    final waiting = controller.pendingTodayCount;

    final Color bannerColor;
    final IconData signalIcon;
    switch (condition) {
      case NetworkCondition.online:
        bannerColor = const Color(0xFF0F766E);
        signalIcon = Icons.signal_cellular_alt_rounded;
        break;
      case NetworkCondition.flaky:
        bannerColor = const Color(0xFFB45309);
        signalIcon = Icons.signal_cellular_alt_2_bar_rounded;
        break;
      case NetworkCondition.offline:
        bannerColor = const Color(0xFFB91C1C);
        signalIcon = Icons.signal_cellular_off_rounded;
        break;
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(signalIcon, size: 18, color: bannerColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Signal Simulator: ${condition.label}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: bannerColor,
                    ),
                  ),
                ),
                Text(
                  '$synced/$total synced',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: NetworkCondition.values.map((option) {
                final selected = option == condition;
                return ChoiceChip(
                  key: Key('network_${option.name}'),
                  label: Text(option.label),
                  selected: selected,
                  onSelected: (_) => controller.setNetworkCondition(option),
                );
              }).toList(),
            ),
            if (waiting > 0) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                '$waiting visit${waiting == 1 ? '' : 's'} queued on device — nothing is lost if you close the app.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey.shade800,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyVisitsView extends StatelessWidget {
  const _EmptyVisitsView({
    required this.onLogVisit,
    required this.onLoadSamples,
  });

  final VoidCallback onLogVisit;
  final VoidCallback onLoadSamples;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.storefront_outlined,
              size: 56,
              color: Theme.of(context).colorScheme.primary.withOpacity(0.75),
            ),
            const SizedBox(height: 16),
            Text(
              'No visits logged today',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Log every shop visit right away — records save on your phone first and sync automatically when signal returns.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Colors.grey.shade700,
                  ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onLogVisit,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Log First Visit'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: onLoadSamples,
              child: const Text('Add 2 sample visits'),
            ),
          ],
        ),
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({
    required this.visit,
    required this.onRetry,
    this.onTapPhoto,
  });

  final Visit visit;
  final VoidCallback onRetry;
  final VoidCallback? onTapPhoto;

  @override
  Widget build(BuildContext context) {
    final Uint8List? photoBytes =
        visit.photoBase64 != null ? base64Decode(visit.photoBase64!) : null;

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        visit.shopName,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: <Widget>[
                          _OutcomeChip(outcome: visit.outcome),
                          const SizedBox(width: 8),
                          Text(
                            _formatTime(visit.createdAt),
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Colors.grey.shade600,
                                    ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (photoBytes != null) ...<Widget>[
                  const SizedBox(width: 10),
                  InkWell(
                    onTap: onTapPhoto,
                    borderRadius: BorderRadius.circular(8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        photoBytes,
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (visit.note.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                visit.note,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                SyncStatusBadge(visit: visit),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _statusDetail(visit),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.grey.shade700,
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (visit.syncStatus == SyncStatus.failed)
                  TextButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Retry'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 32),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _statusDetail(Visit visit) {
    switch (visit.syncStatus) {
      case SyncStatus.synced:
        return visit.syncedAt != null
            ? 'Uploaded at ${_formatTime(visit.syncedAt!)}'
            : 'Uploaded';
      case SyncStatus.pending:
        return 'Saved locally';
      case SyncStatus.syncing:
        return 'Sending to server...';
      case SyncStatus.failed:
        final reason = visit.lastError ?? 'Upload failed';
        return '$reason • auto-retry queued';
    }
  }

  static String _formatTime(DateTime dateTime) {
    final local = dateTime.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }
}

class _OutcomeChip extends StatelessWidget {
  const _OutcomeChip({required this.outcome});

  final VisitOutcome outcome;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.65),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        outcome.label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onPrimaryContainer,
        ),
      ),
    );
  }
}
