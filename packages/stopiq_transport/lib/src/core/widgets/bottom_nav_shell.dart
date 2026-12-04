import 'package:flutter/material.dart';

import 'package:stopiq_transport/src/core/design/design_tokens.dart';

/// Describes a single tab in the bottom navigation bar.
class BottomNavItem {
  const BottomNavItem({required this.icon, required this.label});

  /// Material Symbols Rounded icon for the tab.
  final IconData icon;

  /// Text label displayed below the icon.
  final String label;
}

/// A scaffold wrapper that adds a themed [BottomNavigationBar].
///
/// Use this as the top-level shell for pages that share the same bottom bar.
/// The active page is supplied via [child]; tab switching is handled
/// externally through [currentIndex] and [onTap].
class BottomNavShell extends StatelessWidget {
  const BottomNavShell({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    required this.child,
  });

  /// Index of the currently selected tab.
  final int currentIndex;

  /// Called when a tab is tapped with the new index.
  final ValueChanged<int> onTap;

  /// Tab definitions (icon + label).
  final List<BottomNavItem> items;

  /// The page body displayed above the navigation bar.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: child,
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: currentIndex,
        onTap: onTap,
        backgroundColor: AppColors.bgSecondary,
        selectedItemColor: AppColors.emerald,
        unselectedItemColor: AppColors.textDisabled,
        type: BottomNavigationBarType.fixed,
        showSelectedLabels: true,
        showUnselectedLabels: true,
        items: items
            .map(
              (item) => BottomNavigationBarItem(
                icon: Icon(item.icon),
                label: item.label,
              ),
            )
            .toList(),
      ),
    );
  }
}
