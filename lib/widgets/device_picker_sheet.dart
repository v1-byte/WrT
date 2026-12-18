import 'package:flutter/material.dart';
import '../models/device_catalog.dart';

/// Buka katalog HP: cari berdasarkan nama/kode model, saring per merek, lalu
/// ketuk untuk memilih. Mengembalikan perangkat terpilih, atau null bila
/// ditutup tanpa memilih.
Future<DeviceSpec?> showDevicePicker(
  BuildContext context, {
  String? selectedName,
}) {
  return showModalBottomSheet<DeviceSpec>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _DevicePickerSheet(selectedName: selectedName),
  );
}

class _DevicePickerSheet extends StatefulWidget {
  final String? selectedName;

  const _DevicePickerSheet({this.selectedName});

  @override
  State<_DevicePickerSheet> createState() => _DevicePickerSheetState();
}

class _DevicePickerSheetState extends State<_DevicePickerSheet> {
  final _search = TextEditingController();
  String _query = '';
  String? _brand; // null = semua merek

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final results = searchDeviceCatalog(_query, brand: _brand);
    final selected = widget.selectedName == null
        ? null
        : findDeviceSpec(widget.selectedName!);

    // Daftar datar: judul merek diselingi perangkatnya.
    final rows = <Widget>[];
    String? lastBrand;
    for (final d in results) {
      if (d.brand != lastBrand) {
        lastBrand = d.brand;
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(d.brand, style: theme.textTheme.titleSmall),
        ));
      }
      rows.add(ListTile(
        dense: true,
        leading: const Icon(Icons.phone_android),
        title: Text(d.name),
        subtitle: Text('${d.uaModel} · ${d.summary}'),
        trailing: identical(d, selected)
            ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
            : null,
        onTap: () => Navigator.pop(context, d),
      ));
    }

    return SafeArea(
      child: Padding(
        // Naik di atas keyboard saat mengetik pencarian.
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _search,
                  autofocus: false,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Cari HP',
                    hintText: 'contoh: A54, Redmi, SM-S918B',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Hapus pencarian',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(44),
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: const Text('Semua'),
                        selected: _brand == null,
                        onSelected: (_) => setState(() => _brand = null),
                      ),
                    ),
                    for (final b in kDeviceBrands)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(b),
                          selected: _brand == b,
                          onSelected: (_) => setState(() => _brand = b),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  '${results.length} dari ${kDeviceCatalog.length} HP. '
                  'Pilih salah satu agar User-Agent, layar, core, dan RAM '
                  'saling cocok.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              Expanded(
                child: results.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Tidak ada HP yang cocok. Anda tetap bisa '
                            'mengetik nama sendiri di kolom Nama perangkat; '
                            'spesifikasinya lalu memakai profil identitas.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      )
                    : ListView(children: rows),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
