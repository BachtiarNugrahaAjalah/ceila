import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../assistant/presentation/pages/assistant_chat_page.dart';
import '../../../entries/presentation/pages/entries_page.dart';

class HomeShellPage extends StatefulWidget {
  const HomeShellPage({super.key});

  @override
  State<HomeShellPage> createState() => _HomeShellPageState();
}

class _HomeShellPageState extends State<HomeShellPage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [EntriesPage(), AssistantChatPage()],
      ),
      bottomNavigationBar: Container(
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
            NavigationDestination(
              icon: Icon(Icons.notes_outlined, color: colors.textSecondary),
              selectedIcon: Icon(Icons.notes_rounded, color: colors.task.fg),
              label: 'Catatan',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.chat_bubble_outline_rounded,
                color: colors.textSecondary,
              ),
              selectedIcon: Icon(
                Icons.chat_bubble_rounded,
                color: colors.task.fg,
              ),
              label: 'Asisten',
            ),
          ],
        ),
      ),
    );
  }
}
