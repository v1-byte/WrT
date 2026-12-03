import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../screens/settings_screen.dart';
import '../services/copilot_service.dart';
import 'network_diagnostics_view.dart';

Future<void> showCopilotSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const _CopilotSheet(),
  );
}

class _CopilotSheet extends StatefulWidget {
  const _CopilotSheet();

  @override
  State<_CopilotSheet> createState() => _CopilotSheetState();
}

class _CopilotSheetState extends State<_CopilotSheet> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  /// false = obrolan, true = tab Diagnosa jaringan.
  bool _diag = false;

  static const _suggestions = [
    'Apa fungsi profil identitas?',
    'Bagaimana cara memakai lokasi custom?',
    'Bagaimana proxy bekerja di WRT?',
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(AppState state, [String? text]) {
    final t = (text ?? _input.text).trim();
    if (t.isEmpty) return;
    _input.clear();
    state.copilot.send(t, apiKey: state.openRouterKey, model: state.openRouterModel);
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final chat = state.copilot;
    final theme = Theme.of(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final hasKey = state.openRouterKey.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Kopilot AI', style: theme.textTheme.titleMedium),
                        Text(
                          state.openRouterModel.trim().isEmpty
                              ? CopilotChat.defaultModel
                              : state.openRouterModel.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedBuilder(
                    animation: chat,
                    builder: (context, _) => IconButton(
                      tooltip: 'Hapus percakapan',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: chat.messages.isEmpty ? null : chat.clear,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.chat_bubble_outline),
                    label: Text('Obrolan'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.network_check),
                    label: Text('Diagnosa jaringan'),
                  ),
                ],
                selected: {_diag},
                onSelectionChanged: (s) => setState(() => _diag = s.first),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _diag
                  ? NetworkDiagnosticsView(
                      // Tanpa API key, tombol "Tanya Kopilot" disembunyikan.
                      onAskCopilot: hasKey
                          ? (msg) {
                              setState(() => _diag = false);
                              _send(state, msg);
                            }
                          : null,
                    )
                  : !hasKey
                  ? _NoKey(onOpenSettings: () {
                      Navigator.of(context).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SettingsScreen()),
                      );
                    })
                  : AnimatedBuilder(
                      animation: chat,
                      builder: (context, _) {
                        _toBottom();
                        if (chat.messages.isEmpty) {
                          return _Empty(
                            suggestions: _suggestions,
                            onTap: (s) => _send(state, s),
                          );
                        }
                        return ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(16),
                          itemCount: chat.messages.length,
                          itemBuilder: (context, i) {
                            final m = chat.messages[i];
                            final mine = m.role == 'user';
                            final typing =
                                !mine && m.text.isEmpty && chat.busy;
                            return Align(
                              alignment: mine
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.sizeOf(context).width * 0.82,
                                ),
                                decoration: BoxDecoration(
                                  color: mine
                                      ? theme.colorScheme.primaryContainer
                                      : theme.colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: typing
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : SelectableText(m.text),
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
            AnimatedBuilder(
              animation: chat,
              builder: (context, _) => (_diag || chat.error == null)
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Text(
                        chat.error!,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
                      ),
                    ),
            ),
            if (hasKey && !_diag)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 8, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.newline,
                        decoration: const InputDecoration(
                          hintText: 'Tanya Kopilot…',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedBuilder(
                      animation: chat,
                      builder: (context, _) => chat.busy
                          ? IconButton.filledTonal(
                              tooltip: 'Berhenti',
                              icon: const Icon(Icons.stop),
                              onPressed: chat.stop,
                            )
                          : IconButton.filled(
                              tooltip: 'Kirim',
                              icon: const Icon(Icons.send),
                              onPressed: () => _send(state),
                            ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final List<String> suggestions;
  final ValueChanged<String> onTap;
  const _Empty({required this.suggestions, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Halo! Saya Kopilot WRT.', style: theme.textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(
          'Tanya apa saja tentang fitur WRT atau hal umum. '
          'Percakapan dikirim ke OpenRouter dan tidak disimpan di perangkat.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in suggestions)
              ActionChip(label: Text(s), onPressed: () => onTap(s)),
          ],
        ),
      ],
    );
  }
}

class _NoKey extends StatelessWidget {
  final VoidCallback onOpenSettings;
  const _NoKey({required this.onOpenSettings});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.key_outlined, size: 40),
            const SizedBox(height: 12),
            const Text(
              'API key OpenRouter belum diisi.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onOpenSettings,
              child: const Text('Buka Pengaturan'),
            ),
          ],
        ),
      ),
    );
  }
}
