import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../screens/device_profile_screen.dart';
import '../services/apply_profile.dart';

/// Satu tombol: terapkan Setting profil ke WRT Web dan GPS sistem
/// (WRT Droid / aplikasi lain), lalu tampilkan apa yang berlaku dan apa yang
/// tidak bisa diubah oleh aplikasi biasa.
class ApplyProfileButton extends StatefulWidget {
  /// true = tombol utama (FilledButton), false = tombol tipis (Outlined).
  final bool filled;

  const ApplyProfileButton({super.key, this.filled = true});

  @override
  State<ApplyProfileButton> createState() => _ApplyProfileButtonState();
}

class _ApplyProfileButtonState extends State<ApplyProfileButton> {
  bool _busy = false;

  Future<void> _apply() async {
    if (_busy) return;
    final state = context.read<AppState>();
    if (!state.deviceProfile.isComplete) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(const SnackBar(
        content: Text('Lengkapi Setting profil dulu (nama, IP, lokasi, email).'),
      ));
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const DeviceProfileScreen()),
      );
      return;
    }
    setState(() => _busy = true);
    final report = await state.applyDeviceProfileEverywhere();
    if (!mounted) return;
    setState(() => _busy = false);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ApplyReportSheet(report: report),
    );
  }

  @override
  Widget build(BuildContext context) {
    final icon = _busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.done_all);
    final label = Text(_busy ? 'Menerapkan…' : 'Terapkan profil ke semua');
    return widget.filled
        ? FilledButton.icon(
            onPressed: _busy ? null : _apply, icon: icon, label: label)
        : OutlinedButton.icon(
            onPressed: _busy ? null : _apply, icon: icon, label: label);
  }
}

class ApplyReportSheet extends StatelessWidget {
  final ApplyReport report;

  const ApplyReportSheet({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text('Hasil penerapan', style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(report.summary, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            for (final i in report.items) _ItemTile(item: i),
          ],
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  final ApplyItem item;

  const _ItemTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, Color color) = switch (item.status) {
      ApplyStatus.applied => (Icons.check_circle, scheme.primary),
      ApplyStatus.needsAction => (Icons.error_outline, scheme.error),
      ApplyStatus.info => (Icons.info_outline, scheme.outline),
      ApplyStatus.notPossible => (Icons.block, scheme.outline),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.target,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(item.detail, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
