import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../utils/url_policy.dart';
import 'webview_screen.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final fmt = DateFormat('dd MMM yyyy · HH:mm');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat situs'),
        actions: [
          if (state.history.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: 'Hapus semua',
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
        scrollable: true,
                    title: const Text('Hapus semua riwayat situs?'),
                    content: const Text('Semua daftar situs akan dihapus, termasuk yang diberi bintang.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Batal'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Hapus'),
                      ),
                    ],
                  ),
                );
                if (ok == true) await state.clearHistory();
              },
            ),
        ],
      ),
      body: state.history.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Belum ada situs yang pernah dibuka.\nSitus yang Anda buka lewat WRT Web akan muncul di sini.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              itemCount: state.history.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final e = state.history[i];
                return ListTile(
                  leading: IconButton(
                    tooltip: e.isFavorite ? 'Hapus dari favorit' : 'Jadikan favorit',
                    icon: Icon(
                      e.isFavorite ? Icons.star : Icons.star_border,
                      color: e.isFavorite ? Colors.amber : null,
                    ),
                    onPressed: () => state.toggleFavorite(e.id),
                  ),
                  title: Text(
                    e.title?.isNotEmpty == true ? e.title! : e.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${e.url}\n${fmt.format(e.visitedAt)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: true,
                  trailing: IconButton(
                    tooltip: 'Hapus dari riwayat',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => state.removeHistory(e.id),
                  ),
                  onTap: () {
                    final safe = UrlPolicy.normalize(e.url);
                    if (safe == null || state.activeProfile == null) return;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WebViewScreen(
                          url: safe,
                          profile: state.activeProfile!,
                          onVisited: (url, title) {
                            state.addHistory(url: url, title: title);
                          },
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}
