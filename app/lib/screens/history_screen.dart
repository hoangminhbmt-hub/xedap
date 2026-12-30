import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../places.dart';
import '../storage.dart';
import '../widgets.dart';
import 'all_routes_screen.dart';
import 'learn_screen.dart';
import 'share_screen.dart';
import 'summary_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Ride>? _rides;

  @override
  void initState() {
    super.initState();
    _load();
    RideStore.changes.addListener(_load);
  }

  @override
  void dispose() {
    RideStore.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final r = await RideStore.all();
    if (mounted) setState(() => _rides = r);
  }

  @override
  Widget build(BuildContext context) {
    final rides = _rides;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch sử'),
        actions: [
          if (rides != null && rides.isNotEmpty)
            TextButton.icon(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => AllRoutesScreen(rides))),
              icon: const Icon(Icons.map_outlined),
              label: const Text('Bản đồ'),
            ),
        ],
      ),
      body: Column(
        children: [
          ListTile(
            leading: const CircleAvatar(
              backgroundColor: kPanel,
              child: Icon(Icons.explore_outlined, color: kAccent),
            ),
            title: const Text(
              'Đạp thử',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Chuyến và lộ trình đã lưu, không cộng vào số km thật',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openLearn(context, saved: true),
          ),
          const Divider(height: 1),
          Expanded(child: _list(rides)),
        ],
      ),
    );
  }

  Widget _list(List<Ride>? rides) => rides == null
      ? const Center(child: CircularProgressIndicator())
      : rides.isEmpty
      ? const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Chưa có chuyến đi nào.\nBấm "Bắt đầu" ở tab Chạy để ghi chuyến đầu tiên.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white60),
            ),
          ),
        )
      : ListView(
          children: [
            _summary(rides),
            for (final r in rides)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: kPanel,
                  child: Icon(modeIcon(r.mode), color: kAccent),
                ),
                title: Text(
                  '${rideDist(r)} ${rideDistUnit(r)} • ${fmtDur(r.movingSec)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${fmtDate(r.start)}\n'
                  '${r.places.isEmpty ? '' : '${fromTo(r.places)} • '}'
                  '${r.mode.isWalk ? 'Đi bộ · nhịp ${fmtPace(r.avgKmh)}/km' : 'TB ${fmtNum(r.avgKmh)} km/h'}',
                ),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: 'Chia sẻ',
                  icon: const Icon(Icons.ios_share, color: kAccent),
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => ShareScreen(r))),
                ),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => SummaryScreen(r))),
              ),
          ],
        );

  Widget _summary(List<Ride> rides) {
    final now = DateTime.now();
    final weekStart = DateTime(
      now.year,
      now.month,
      now.day - (now.weekday - 1),
    );
    final monthStart = DateTime(now.year, now.month);
    Widget block(String title, Iterable<Ride> list) {
      final km = list.fold<double>(0, (a, r) => a + r.distanceM);
      final sec = list.fold<int>(0, (a, r) => a + r.movingSec);
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: kAccent,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Stat('Quãng đường', fmtNum(km / 1000), 'km'),
            const SizedBox(height: 6),
            Text(
              '${list.length} chuyến • ${fmtDur(sec)}',
              style: const TextStyle(color: Colors.white60),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          block('Tuần này', rides.where((r) => !r.start.isBefore(weekStart))),
          block('Tháng này', rides.where((r) => !r.start.isBefore(monthStart))),
        ],
      ),
    );
  }
}
