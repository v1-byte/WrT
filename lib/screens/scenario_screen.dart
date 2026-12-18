import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../models/scenario_preset.dart';
import '../providers/app_state.dart';
import '../services/locale_map.dart';
import 'proxy_manager_screen.dart';

/// Skenario satu ketukan: lokasi + zona waktu + bahasa + proxy + akurasi.
/// Bahasa mengikuti zona waktu lokasi (tidak diatur terpisah).
class ScenarioScreen extends StatelessWidget {
  const ScenarioScreen({super.key});

  Future<void> _apply(BuildContext context, ScenarioPreset p) async {
    final state = context.read<AppState>();
    await state.applyScenario(p);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Skenario "${p.name}" aktif: ${p.timezone}, '
            '${p.language}'
            '${p.proxyId.isEmpty ? ', tanpa proxy' : ''}'),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Skenario'),
        actions: [
          if (state.activeScenarioId != null)
            TextButton(
              onPressed: state.clearScenario,
              child: const Text('Lepas'),
            ),
          IconButton(
            tooltip: 'Daftar proxy',
            icon: const Icon(Icons.dns_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ProxyManagerScreen()),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Skenario baru',
        onPressed: () => _edit(context, null),
        child: const Icon(Icons.add),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final p in state.scenarios)
            Card(
              color: p.id == state.activeScenarioId ? cs.primaryContainer : null,
              child: ListTile(
                leading: Text(p.emoji, style: const TextStyle(fontSize: 28)),
                title: Text(p.name),
                subtitle: Text(
                  '${p.locationName} · ${p.timezone} · ${p.language}\n'
                  'Proxy: ${_proxyName(state, p.proxyId)} · akurasi ±${p.accuracy.round()} m',
                ),
                isThreeLine: true,
                onTap: () => _apply(context, p),
                trailing: IconButton(
                  tooltip: 'Ubah',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _edit(context, p),
                ),
              ),
            ),
          const SizedBox(height: 72),
        ],
      ),
    );
  }

  String _proxyName(AppState s, String id) {
    if (id.isEmpty) return 'tanpa proxy';
    for (final e in s.proxies) {
      if (e.id == id) return e.label;
    }
    return 'tidak ditemukan (halaman akan diblokir)';
  }

  void _edit(BuildContext context, ScenarioPreset? p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ScenarioForm(preset: p),
    );
  }
}

class _ScenarioForm extends StatefulWidget {
  final ScenarioPreset? preset;
  const _ScenarioForm({this.preset});

  @override
  State<_ScenarioForm> createState() => _ScenarioFormState();
}

class _ScenarioFormState extends State<_ScenarioForm> {
  late final _name = TextEditingController(text: widget.preset?.name ?? '');
  late final _emoji = TextEditingController(text: widget.preset?.emoji ?? '📍');
  late final _place = TextEditingController(text: widget.preset?.locationName ?? '');
  late final _lat = TextEditingController(text: widget.preset?.lat.toString() ?? '');
  late final _lng = TextEditingController(text: widget.preset?.lng.toString() ?? '');
  late final _tz = TextEditingController(text: widget.preset?.timezone ?? '');
  late double _acc = widget.preset?.accuracy ?? 15;
  late String _proxyId = widget.preset?.proxyId ?? '';
  String? _err;

  @override
  void dispose() {
    for (final c in [_name, _emoji, _place, _lat, _lng, _tz]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final lat = double.tryParse(_lat.text.trim().replaceAll(',', '.'));
    final lng = double.tryParse(_lng.text.trim().replaceAll(',', '.'));
    final tz = _tz.text.trim();
    if (_name.text.trim().isEmpty ||
        lat == null || lat < -90 || lat > 90 ||
        lng == null || lng < -180 || lng > 180 ||
        tz.isEmpty) {
      setState(() => _err = 'Nama, koordinat valid, dan zona waktu (mis. Asia/Singapore) wajib diisi.');
      return;
    }
    final old = widget.preset;
    final p = ScenarioPreset(
      id: old?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      emoji: _emoji.text.trim().isEmpty ? '📍' : _emoji.text.trim(),
      locationName: _place.text.trim().isEmpty ? _name.text.trim() : _place.text.trim(),
      lat: lat,
      lng: lng,
      accuracy: _acc,
      timezone: tz,
      proxyId: _proxyId,
      languageFallback: old?.languageFallback ?? 'en-US',
    );
    await context.read<AppState>().saveScenario(p);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    InputDecoration d(String l, {String? h}) =>
        InputDecoration(labelText: l, hintText: h, border: const OutlineInputBorder());
    final lang = localeForTimezone(_tz.text) ?? widget.preset?.languageFallback ?? 'en-US';
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              SizedBox(width: 72, child: TextField(controller: _emoji, decoration: d('Ikon'))),
              const SizedBox(width: 12),
              Expanded(child: TextField(controller: _name, decoration: d('Nama skenario'))),
            ]),
            const SizedBox(height: 12),
            TextField(controller: _place, decoration: d('Nama lokasi')),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(
                controller: _lat,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: d('Lintang'))),
              const SizedBox(width: 12),
              Expanded(child: TextField(
                controller: _lng,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: d('Bujur'))),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _tz,
              autocorrect: false,
              onChanged: (_) => setState(() {}),
              decoration: d('Zona waktu', h: 'Asia/Singapore').copyWith(
                helperText: 'Bahasa otomatis: $lang',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: state.proxies.any((e) => e.id == _proxyId) ? _proxyId : '',
              decoration: d('Proxy'),
              items: [
                const DropdownMenuItem(value: '', child: Text('Tanpa proxy')),
                for (final e in state.proxies)
                  DropdownMenuItem(value: e.id, child: Text(e.label)),
              ],
              onChanged: (v) => setState(() => _proxyId = v ?? ''),
            ),
            const SizedBox(height: 8),
            Text('Akurasi lokasi: ±${_acc.round()} m'),
            Slider(
              value: _acc.clamp(3, 200),
              min: 3, max: 200, divisions: 197,
              onChanged: (v) => setState(() => _acc = v),
            ),
            if (_err != null)
              Text(_err!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 8),
            Row(children: [
              if (widget.preset != null)
                TextButton(
                  onPressed: () async {
                    await context.read<AppState>().removeScenario(widget.preset!.id);
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text('Hapus'),
                ),
              const Spacer(),
              FilledButton(onPressed: _save, child: const Text('Simpan')),
            ]),
          ],
        ),
      ),
    );
  }
}
