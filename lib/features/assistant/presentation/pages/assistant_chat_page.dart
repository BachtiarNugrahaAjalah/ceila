import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/tables.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/assistant_config.dart';
import '../bloc/assistant_bloc.dart';
import '../bloc/assistant_event_state.dart';
import 'assistant_settings_page.dart';

class AssistantChatPage extends StatefulWidget {
  const AssistantChatPage({super.key});

  @override
  State<AssistantChatPage> createState() => _AssistantChatPageState();
}

class _AssistantChatPageState extends State<AssistantChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _lastMessageCount = 0;

  static const _starterPrompts = [
    'Catat keluar 25rb beli kopi',
    'Ringkasan keuangan bulan ini',
    'Ada tugas yang terlambat?',
    'Cek jadwal servis kendaraan',
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send([String? overrideText]) {
    final text = (overrideText ?? _input.text).trim();
    if (text.isEmpty) return;
    if (overrideText == null) _input.clear();
    context.read<AssistantBloc>().add(AssistantMessageSent(text));
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final reducedMotion = MediaQuery.disableAnimationsOf(context);
      final target = _scroll.position.maxScrollExtent;
      if (reducedMotion) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Asisten Ceila'),
        actions: [
          BlocBuilder<AssistantBloc, AssistantState>(
            buildWhen: (a, b) => a.config != b.config,
            builder: (context, state) {
              final tone = state.config.isAiReady
                  ? colors.task
                  : colors.maintenance;
              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ActionChip(
                  backgroundColor: tone.bg,
                  side: BorderSide.none,
                  label: Text(
                    state.config.provider == AssistantProviderKind.offline
                        ? 'Offline'
                        : (state.config.isAiReady ? 'AI Aktif' : 'Atur Key'),
                    style: TextStyle(
                      color: tone.fg,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AssistantSettingsPage(),
                    ),
                  ),
                ),
              );
            },
          ),
          BlocBuilder<AssistantBloc, AssistantState>(
            buildWhen: (a, b) => a.messages.isEmpty != b.messages.isEmpty,
            builder: (context, state) {
              if (state.messages.isEmpty) return const SizedBox(width: 8);
              return IconButton(
                tooltip: 'Bersihkan riwayat chat',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: () => _confirmClear(context),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: BlocConsumer<AssistantBloc, AssistantState>(
              listenWhen: (prev, next) =>
                  prev.messages.length != next.messages.length ||
                  prev.sending != next.sending,
              listener: (context, state) {
                if (state.messages.length != _lastMessageCount ||
                    state.sending) {
                  _lastMessageCount = state.messages.length;
                  _scrollToBottom();
                }
              },
              builder: (context, state) {
                if (state.loading) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 12),
                        Text(
                          'Memuat obrolan...',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  );
                }

                if (state.error != null) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CeilaIconBadge(
                            icon: Icons.error_outline,
                            tone: colors.expense,
                            size: 52,
                            iconSize: 26,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            state.error!,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => context
                                .read<AssistantBloc>()
                                .add(const AssistantStarted()),
                            child: const Text('Coba lagi'),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                if (state.messages.isEmpty && !state.sending) {
                  return _buildEmptyState(context, state.config, colors);
                }

                return ListView.separated(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  itemCount: state.messages.length + (state.sending ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    if (state.sending && index == state.messages.length) {
                      return _TypingBubble(
                        status: state.statusText ?? 'Ceila sedang memproses...',
                      );
                    }
                    return _MessageBubble(message: state.messages[index]);
                  },
                );
              },
            ),
          ),
          _buildComposer(context, colors),
        ],
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    AssistantConfig config,
    CeilaColors colors,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      children: [
        Center(
          child: CeilaIconBadge(
            icon: Icons.chat_bubble_outline_rounded,
            tone: colors.task,
            size: 60,
            iconSize: 28,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Halo, ada yang bisa Ceila bantu?',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          config.isAiReady
              ? 'Tanya soal tugas, keuangan, atau servis kendaraanmu, atau langsung suruh Ceila mencatat.'
              : 'Mode offline siap menerima perintah cepat. Pasang API key gratis di Pengaturan AI kalau ingin obrolan bebas.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 22),
        Text(
          'Coba mulai dengan:',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final prompt in _starterPrompts)
              ActionChip(
                label: Text(prompt),
                onPressed: () => _send(prompt),
              ),
          ],
        ),
        if (!config.isAiReady) ...[
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const AssistantSettingsPage(),
              ),
            ),
            icon: const Icon(Icons.tune_rounded),
            label: const Text('Atur API key AI gratis (Gemini / Groq)'),
          ),
        ],
      ],
    );
  }

  Widget _buildComposer(BuildContext context, CeilaColors colors) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: SafeArea(
        top: false,
        child: BlocBuilder<AssistantBloc, AssistantState>(
          buildWhen: (a, b) => a.sending != b.sending,
          builder: (context, state) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: 'Tanya atau suruh Ceila...',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: state.sending ? null : _send,
                    child: const Tooltip(
                      message: 'Kirim pesan',
                      child: Icon(Icons.send_rounded, size: 20),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Bersihkan riwayat chat?'),
        content: const Text(
          'Semua pesan obrolan akan dihapus. Catatan, keuangan, kendaraan, dan memori pribadimu tetap aman.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Bersihkan'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      context.read<AssistantBloc>().add(const AssistantChatCleared());
    }
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  const _MessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final isUser = message.role == ChatRole.user;
    final cards = AssistantActionCard.decodeList(message.actionSummary);

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.84,
        ),
        child: Column(
          crossAxisAlignment: isUser
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: isUser ? colors.task.bg : colors.surface,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isUser ? 16 : 4),
                  bottomRight: Radius.circular(isUser ? 4 : 16),
                ),
                border: Border.all(
                  color: isUser
                      ? colors.task.fg.withValues(alpha: 0.25)
                      : colors.border,
                ),
              ),
              child: SelectableText(
                message.content,
                style: TextStyle(
                  color: isUser ? colors.task.fg : colors.textPrimary,
                  fontSize: 14.5,
                  height: 1.4,
                ),
              ),
            ),
            for (final card in cards) ...[
              const SizedBox(height: 6),
              _ActionCardView(messageId: message.id, card: card),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionCardView extends StatelessWidget {
  final int messageId;
  final AssistantActionCard card;

  const _ActionCardView({required this.messageId, required this.card});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final isDanger =
        card.kind == 'confirm_delete_entry' ||
        card.kind == 'confirm_delete_memory' ||
        card.kind == 'deleted_entry' ||
        card.kind == 'deleted_memory';
    final isUpdate = card.kind == 'confirm_update_entry';
    final tone = isDanger
        ? colors.expense
        : (isUpdate ? colors.task : colors.income);
    final icon = switch (card.kind) {
      'saved_entry' => Icons.check_circle_outline,
      'completed_task' => Icons.task_alt_rounded,
      'updated_entry' || 'confirm_update_entry' => Icons.edit_outlined,
      'updated_km' => Icons.speed_outlined,
      'saved_memory' => Icons.bookmark_added_outlined,
      'confirm_delete_entry' || 'confirm_delete_memory' =>
        Icons.warning_amber_rounded,
      _ => Icons.delete_outline,
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tone.fg.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CeilaIconBadge(icon: icon, tone: tone, size: 34, iconSize: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      card.subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (card.needsConfirmation) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => context.read<AssistantBloc>().add(
                    AssistantActionConfirmed(
                      messageId: messageId,
                      card: card,
                      approved: false,
                    ),
                  ),
                  child: const Text('Batal'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: isUpdate ? null : colors.expense.fg,
                    foregroundColor: isUpdate ? null : Colors.white,
                    minimumSize: const Size(44, 40),
                  ),
                  onPressed: () => context.read<AssistantBloc>().add(
                    AssistantActionConfirmed(
                      messageId: messageId,
                      card: card,
                      approved: true,
                    ),
                  ),
                  child: Text(isUpdate ? 'Simpan perubahan' : 'Konfirmasi hapus'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TypingBubble extends StatelessWidget {
  final String status;
  const _TypingBubble({required this.status});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(status, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
