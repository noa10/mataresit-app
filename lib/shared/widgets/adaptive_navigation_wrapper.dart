import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router/app_router.dart';
import '../providers/notification_provider.dart';

/// Main shell: preserves screen content and the five bottom destinations.
class AdaptiveNavigationWrapper extends StatelessWidget {
  const AdaptiveNavigationWrapper({super.key, required this.child});

  final Widget child;

  static const _destinations = [
    _WorkspaceDestination(
      'navigation.overview',
      AppRoutes.dashboard,
      Icons.dashboard_outlined,
      Icons.dashboard,
    ),
    _WorkspaceDestination(
      'navigation.receipts',
      AppRoutes.receipts,
      Icons.receipt_long_outlined,
      Icons.receipt_long,
    ),
    _WorkspaceDestination(
      'navigation.claims',
      AppRoutes.claims,
      Icons.request_page_outlined,
      Icons.request_page,
    ),
    _WorkspaceDestination(
      'navigation.teams',
      AppRoutes.teams,
      Icons.groups_outlined,
      Icons.groups,
    ),
    _WorkspaceDestination(
      'navigation.settings',
      AppRoutes.settings,
      Icons.settings_outlined,
      Icons.settings,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    final selectedIndex = _selectedIndexForLocation(location);

    return Scaffold(
      body: SafeArea(bottom: false, child: child),
      bottomNavigationBar: _LedgerBottomBar(
        destinations: _destinations,
        selectedIndex: selectedIndex,
      ),
    );
  }

  int _selectedIndexForLocation(String location) {
    final exactIndex = _destinations.indexWhere(
      (destination) =>
          location == destination.route ||
          location.startsWith('${destination.route}/'),
    );
    if (exactIndex != -1) return exactIndex;

    if (location == AppRoutes.profile ||
        location == AppRoutes.notifications ||
        location == AppRoutes.settings ||
        location.startsWith('${AppRoutes.settings}/')) {
      return 4;
    }
    if (location == AppRoutes.search ||
        location == AppRoutes.analytics ||
        location == AppRoutes.duplicates) {
      return 1;
    }
    if (location == AppRoutes.missions || location == AppRoutes.leaderboard) {
      return 0;
    }
    return 0;
  }
}

class _WorkspaceDestination {
  const _WorkspaceDestination(
    this.label,
    this.route,
    this.icon,
    this.selectedIcon,
  );

  final String label;
  final String route;
  final IconData icon;
  final IconData selectedIcon;
}

/// Standard bottom menu: five primary destinations with a ledger indicator.
class _LedgerBottomBar extends ConsumerWidget {
  const _LedgerBottomBar({
    required this.destinations,
    required this.selectedIndex,
  });

  final List<_WorkspaceDestination> destinations;
  final int selectedIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    // Keep the unread stream active while navigating outside Settings.
    final unreadCount = ref.watch(unreadNotificationCountProvider);
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              for (var index = 0; index < destinations.length; index++)
                Expanded(
                  child: _LedgerBottomBarItem(
                    destination: destinations[index],
                    selected: index == selectedIndex,
                    unreadCount: destinations[index].route == AppRoutes.settings
                        ? unreadCount
                        : 0,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LedgerBottomBarItem extends StatelessWidget {
  const _LedgerBottomBarItem({
    required this.destination,
    required this.selected,
    required this.unreadCount,
  });

  final _WorkspaceDestination destination;
  final bool selected;
  final int unreadCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final icon = Icon(
      selected ? destination.selectedIcon : destination.icon,
      size: 20,
      color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
    );
    return Semantics(
      selected: selected,
      button: true,
      value: unreadCount > 0
          ? 'settings.notificationInbox.unread'.plural(unreadCount)
          : null,
      child: InkWell(
        onTap: selected ? null : () => context.go(destination.route),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              width: 44,
              height: 26,
              decoration: BoxDecoration(
                color: selected ? colors.primaryContainer : Colors.transparent,
                borderRadius: BorderRadius.circular(13),
              ),
              child: unreadCount > 0
                  ? Center(
                      child: Badge(
                        label: ExcludeSemantics(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: 20,
                              maxHeight: 14,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                unreadCount > 99 ? '99+' : '$unreadCount',
                              ),
                            ),
                          ),
                        ),
                        child: icon,
                      ),
                    )
                  : icon,
            ),
            const SizedBox(height: 3),
            Text(
              destination.label.tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
