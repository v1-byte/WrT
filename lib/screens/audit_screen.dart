import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../utils/audit_targets.dart';
import 'webview_screen.dart';

class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final profile = state.activeProfile;

    return Scaffold(
      appBar: AppBar(title: const Text('Uji privasi')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Profil aktif',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(profile?.name ?? '—'),
                  if (profile != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      [
                        if (profile.effectiveUserAgent.isNotEmpty) 'UA custom',
                        if (profile.blockWebRtc) 'WebRTC diblokir',
                        if (profile.proxy.isNotEmpty) 'Proxy: ${profile.proxy}',
                        '${profile.language} · ${profile.timezone}',
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Buka situs uji di WebView WRT dengan fingerprint & pengaturan profil saat ini. Hasil hanya berlaku untuk sesi ini, bukan seluruh perangkat.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          ...AuditTargets.items.map((item) {
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(item.title),
                subtitle: Text(item.description),
                trailing: const Icon(Icons.open_in_browser),
                onTap: profile == null
                    ? null
                    : () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => WebViewScreen(
                              url: item.url,
                              profile: profile,
                              onVisited: (url, title) {
                                state.addHistory(url: url, title: title);
                              },
                            ),
                          ),
                        );
                      },
              ),
            );
          }),
        ],
      ),
    );
  }
}
