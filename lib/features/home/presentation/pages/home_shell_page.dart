import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../assistant/presentation/pages/assistant_chat_page.dart';
import '../../../entries/presentation/pages/entries_page.dart';
import '../../../finance/presentation/pages/finance_page.dart';
import '../../../vehicles/presentation/pages/vehicles_page.dart';

class HomeShellPage extends StatefulWidget {
  const HomeShellPage({super.key});

  @override
  State<HomeShellPage> createState() => _HomeShellPageState();
}

class _HomeShellPageState extends State<HomeShellPage> {
  static const _destinations = [
    ('Catatan', Icons.notes_outlined, Icons.notes_rounded),
    (
      'Uang',
      Icons.account_balance_wallet_outlined,
      Icons.account_balance_wallet,
    ),
    ('Kendaraan', Icons.two_wheeler_outlined, Icons.two_wheeler),
    ('Asisten', Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded),
  ];

  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);

    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _index = 0);
      },
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: const [
            EntriesPage(),
            FinanceSummaryPage(),
            VehiclesPage(),
            AssistantChatPage(),
          ],
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.border)),
          ),
          child: NavigationBar(
            selectedIndex: _index,
            backgroundColor: colors.surface,
            surfaceTintColor: Colors.transparent,
            indicatorColor: colors.task.bg,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final (label, icon, selectedIcon) in _destinations)
                NavigationDestination(
                  icon: Icon(icon, color: colors.textSecondary),
                  selectedIcon: Icon(selectedIcon, color: colors.task.fg),
                  label: label,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
