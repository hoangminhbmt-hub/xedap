import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../format.dart';
import '../guard.dart';
import '../widgets.dart';

/// Lịch sử báo động: xe bị rung, ra xa, mất kết nối, hú còi – kèm vị trí đỗ xe lúc đó.
class AlarmHistoryScreen extends StatefulWidget {
  const AlarmHistoryScreen({super.key});
  @override
  State<AlarmHistoryScreen> createState() => _AlarmHistoryScreenState();
}

class _AlarmHistoryScreenState extends State<AlarmHistoryScreen> {
  List<Map<String, dynamic>>? _ev;
  int? _sel;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final e = await Guard.i.events();
    if (mounted) setState(() => _ev = e);
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Xoá lịch sử báo động?'),
        content: const Text('Toàn bộ lịch sử báo động sẽ bị xoá khỏi điện thoại.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok == true) {
      await Guard.i.clearEvents();
      _load();
    }
  }

  static LatLng? _pos(Map<String, dynamic> e) {
    final la = e['lat'], lo = e['lng'];
    return la is num && lo is num ? LatLng(la.toDouble(), lo.toDouble()) : null;
  }

  static bool _isAlarm(Map<String, dynamic> e) => e['k'] == 'alarm';

  @override
  Widget build(BuildContext context) {
    final ev = _ev;
    final withPos = <(int, LatLng)>[
      if (ev != null)
        for (var i = 0; i < ev.length; i++)
          if (_pos(ev[i]) != null) (i, _pos(ev[i])!),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch sử báo động'),
        actions: [
          if (ev != null && ev.isNotEmpty)
            IconButton(
                tooltip: 'Xoá', onPressed: _clear, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: ev == null
          ? const Center(child: CircularProgressIndicator())
          : ev.isEmpty
              ? const Center(
                  child: Text('Chưa có báo động nào.', style: TextStyle(color: Colors.white60)))
              : Column(children: [
                  if (withPos.isNotEmpty)
                    SizedBox(
                      height: 240,
                      child: FlutterMap(
                        options: MapOptions(
                          initialCameraFit: withPos.length > 1
                              ? CameraFit.coordinates(
                                  coordinates: [for (final p in withPos) p.$2],
                                  padding: const EdgeInsets.all(40),
                                  maxZoom: 17)
                              : null,
                          initialCenter: withPos.first.$2,
                          initialZoom: 16,
                        ),
                        children: [
                          osmTiles(),
                          MarkerLayer(markers: [
                            for (final (i, p) in withPos.reversed)
                              Marker(
                                point: p,
                                width: _sel == i ? 34 : 22,
                                height: _sel == i ? 34 : 22,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: _isAlarm(ev[i]) ? kDanger : kAccent,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.black, width: 3),
                                  ),
                                ),
                              ),
                          ]),
                          osmAttribution(),
                        ],
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: ev.length,
                      itemBuilder: (c, i) {
                        final e = ev[i];
                        final t = DateTime.fromMillisecondsSinceEpoch(e['t'] as int);
                        return ListTile(
                          selected: _sel == i,
                          leading: Icon(
                              _isAlarm(e) ? Icons.warning_amber_rounded : Icons.notifications_active,
                              color: _isAlarm(e) ? kDanger : kAccent),
                          title: Text('${e['title']}'),
                          subtitle: Text('${fmtDate(t)}\n${e['msg']}'),
                          isThreeLine: true,
                          onTap: () => setState(() => _sel = i),
                        );
                      },
                    ),
                  ),
                ]),
    );
  }
}
