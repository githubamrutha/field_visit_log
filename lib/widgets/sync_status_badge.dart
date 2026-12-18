import 'package:flutter/material.dart';

import '../models/visit.dart';

/// Compact pill displaying a visit's current sync state.
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({super.key, required this.visit});

  final Visit visit;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final IconData? icon;
    final String label;

    switch (visit.syncStatus) {
      case SyncStatus.synced:
        bg = const Color(0xFFE6F4EA);
        fg = const Color(0xFF137333);
        icon = Icons.cloud_done_rounded;
        label = 'Synced';
        break;
      case SyncStatus.pending:
        bg = const Color(0xFFFEF7E0);
        fg = const Color(0xFFB06000);
        icon = Icons.schedule_rounded;
        label = 'Pending sync';
        break;
      case SyncStatus.syncing:
        bg = const Color(0xFFE8F0FE);
        fg = const Color(0xFF1967D2);
        icon = null;
        label = 'Syncing...';
        break;
      case SyncStatus.failed:
        bg = const Color(0xFFFCE8E6);
        fg = const Color(0xFFC5221F);
        icon = Icons.sync_problem_rounded;
        label = visit.retryCount > 0
            ? 'Sync failed (#${visit.retryCount})'
            : 'Sync failed';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (visit.syncStatus == SyncStatus.syncing)
            SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(fg),
              ),
            )
          else if (icon != null)
            Icon(icon, size: 14, color: fg),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
