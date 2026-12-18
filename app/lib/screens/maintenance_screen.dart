import 'package:flutter/material.dart';

import '../format.dart';
import '../maintenance.dart';
import '../models.dart';
import '../settings.dart';
import '../widgets.dart';
import 'reminder_screen.dart';

/// Bảo dưỡng: mỗi hạng mục đếm số km đã đi kể từ lần reset; thay xong thì bấm Reset.
class MaintenanceScreen extends StatelessWidget {
  final VehicleMode? initial;
  const MaintenanceScreen({this.initial, super.key});

  @override
  Widget build(BuildContext context) {
    final first = initial ?? AppSettings.i.mode;
    return DefaultTabController(
      length: 2,
      initialIndex: first == VehicleMode.bike ? 0 : 1,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Bảo dưỡng xe'),
            bottom: const TabBar(tabs: [
              Tab(icon: Icon(Icons.directions_bike), text: 'Xe đạp'),
              Tab(icon: Icon(Icons.two_wheeler), text: 'Xe máy'),
            ]),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _edit(context,
                mode: DefaultTabController.of(context).index == 0
                    ? VehicleMode.bike
                    : VehicleMode.moto),
            icon: const Icon(Icons.add),
            label: const Text('Thêm'),
          ),
          body: ListenableBuilder(
            listenable: Maintenance.i,
            builder: (context, _) => const TabBarView(children: [
              _List(VehicleMode.bike),
              _List(VehicleMode.moto),
            ]),
          ),
        ),
      ),
    );
  }
}

Future<void> _edit(BuildContext context, {MaintItem? item, VehicleMode? mode}) async {
  final m = Maintenance.i;
  final name = TextEditingController(text: item?.name ?? '');
  final every = TextEditingController(text: item?.everyKm.toString() ?? '');
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(item == null ? 'Thêm hạng mục' : 'Sửa hạng mục'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Tên (vd: Thay nhớt máy)'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: every,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Nhắc sau mỗi', suffixText: 'km'),
        ),
      ]),
      actions: [
        if (item != null)
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: const Text('Xoá', style: TextStyle(color: kDanger))),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
        FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Lưu')),
      ],
    ),
  );
  if (r == 'delete' && item != null) {
    await m.remove(item);
    return;
  }
  final km = int.tryParse(every.text.replaceAll('.', '').trim());
  if (r != 'save' || name.text.trim().isEmpty || km == null || km <= 0) return;
  if (item == null) {
    await m.add(MaintItem(mode ?? VehicleMode.moto, name.text.trim(), km));
  } else {
    item
      ..name = name.text.trim()
      ..everyKm = km;
    await m.changed();
  }
}

class _List extends StatelessWidget {
  final VehicleMode mode;
  const _List(this.mode);

  @override
  Widget build(BuildContext context) {
    final items = Maintenance.i.of(mode);
    final mt = Maintenance.i;
    final ch = [
      'Thông báo + giọng nói',
      if (mt.smsOn && mt.smsNumber.isNotEmpty) 'SMS',
      if (mt.emailOn && mt.emailUser.isNotEmpty) 'Email',
    ];
    return ListView(padding: const EdgeInsets.only(top: 8, bottom: 96), children: [
      Card(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        color: const Color(0xFF16351F),
        child: ListTile(
          leading: const Icon(Icons.notifications_active, color: kStart),
          title: const Text('Tự động nhắc khi sắp đến / đến hạn',
              style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('Qua: ${ch.join(' · ')}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const ReminderScreen())),
        ),
      ),
      if (items.isEmpty)
        const Padding(
          padding: EdgeInsets.all(32),
          child: Text('Chưa có hạng mục nào. Bấm "Thêm".',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
        ),
      for (final it in items) _ItemCard(it),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(
          'Mỗi chuyến ${mode.label.toLowerCase()} ghi bằng app tự cộng km vào các mục trên. '
          'Thay / làm xong thì bấm RESET để đếm lại từ 0. Bắt đầu chuyến mà có mục đến hạn, '
          'giọng nói sẽ nhắc. Nhấn vào tên mục để sửa mốc km hoặc xoá.',
          style: const TextStyle(color: Colors.white54, fontSize: 13),
        ),
      ),
    ]);
  }
}

class _ItemCard extends StatelessWidget {
  final MaintItem it;
  const _ItemCard(this.it);

  Future<void> _reset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset "${it.name}"?'),
        content: Text('Bạn vừa thay / làm xong? Số km (${fmtThousands(it.km)} km) sẽ về 0 '
            'và bắt đầu đếm lại.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Không')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset về 0')),
        ],
      ),
    );
    if (ok == true) await Maintenance.i.reset(it);
  }

  @override
  Widget build(BuildContext context) {
    final m = Maintenance.i;
    final due = m.due(it), soon = m.soon(it);
    final color = due ? kDanger : (soon ? kAccent : kStart);
    final at = it.resetAt;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(14),
        border: due ? Border.all(color: kDanger, width: 1.5) : null,
      ),
      child: Row(children: [
        Expanded(
          child: InkWell(
            onTap: () => _edit(context, item: it),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(it.name,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: it.enabled ? null : Colors.white38)),
                ),
                Switch(
                  value: it.enabled,
                  onChanged: (v) {
                    it.enabled = v;
                    Maintenance.i.changed();
                  },
                ),
              ]),
              const SizedBox(height: 4),
              Text.rich(TextSpan(children: [
                TextSpan(
                    text: fmtThousands(it.km),
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: color)),
                TextSpan(
                    text: ' / ${fmtThousands(it.everyKm)} km',
                    style: const TextStyle(color: Colors.white60)),
              ])),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: (it.km / it.everyKm).clamp(0.0, 1.0),
                color: color,
                backgroundColor: Colors.white12,
                minHeight: 6,
                borderRadius: BorderRadius.circular(3),
              ),
              const SizedBox(height: 4),
              Text(
                due ? 'ĐẾN HẠN – ${m.leftText(it)}' : m.leftText(it),
                style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
              ),
              if (at != null)
                Text(
                  'Reset lần trước: ${two(at.day)}/${two(at.month)}/${at.year}'
                  '${it.lastRunKm != null ? ' (lúc đó đã đi ${fmtThousands(it.lastRunKm!)} km)' : ''}',
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Column(children: [
          IconButton.filled(
            style: IconButton.styleFrom(
                backgroundColor: due ? kDanger : const Color(0xFF3A3F47),
                foregroundColor: Colors.white,
                minimumSize: const Size(56, 56)),
            onPressed: () => _reset(context),
            icon: const Icon(Icons.restart_alt, size: 30),
          ),
          const Text('RESET', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
        ]),
      ]),
    );
  }
}
