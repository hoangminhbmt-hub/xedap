import 'package:flutter/material.dart';

import '../models.dart';
import '../settings.dart';
import '../sharing.dart';
import '../storage.dart';
import '../tracker.dart';
import '../voice.dart';
import '../widgets.dart';
import 'summary_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool? _hasVi;

  @override
  void initState() {
    super.initState();
    Voice.hasVietnamese().then((v) {
      if (mounted) setState(() => _hasVi = v);
    });
  }

  Future<void> _demo() async {
    final c = Tracker.i.current;
    final ride = c == null
        ? Sharing.demoRide(weight: AppSettings.i.weight)
        : Sharing.demoRide(lat: c.latitude, lng: c.longitude, weight: AppSettings.i.weight);
    await RideStore.save(ride);
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => SummaryScreen(ride)));
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(t, style: const TextStyle(color: kAccent, fontWeight: FontWeight.w800)),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.i,
      builder: (context, _) {
        final s = AppSettings.i;
        return Scaffold(
          appBar: AppBar(title: const Text('Cài đặt')),
          body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            _head('Phương tiện'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<VehicleMode>(
                segments: const [
                  ButtonSegment(
                      value: VehicleMode.bike,
                      icon: Icon(Icons.directions_bike),
                      label: Text('Xe đạp')),
                  ButtonSegment(
                      value: VehicleMode.moto,
                      icon: Icon(Icons.two_wheeler),
                      label: Text('Xe máy')),
                ],
                selected: {s.mode},
                onSelectionChanged: (v) => s.update((x) => x.mode = v.first),
              ),
            ),
            ListTile(
              title: const Text('Cân nặng (để tính calo)'),
              trailing: Text('${s.weight.round()} kg'),
            ),
            Slider(
              min: 30,
              max: 150,
              divisions: 120,
              value: s.weight,
              onChanged: (v) => s.update((x) => x.weight = v),
            ),
            _head('Thông báo bằng giọng nói'),
            SwitchListTile(
              title: const Text('Bật giọng nói tiếng Việt'),
              subtitle: const Text('Phát qua tai nghe Bluetooth nếu đang kết nối'),
              value: s.voice,
              onChanged: (v) => s.update((x) => x.voice = v),
            ),
            if (_hasVi == false)
              const ListTile(
                leading: Icon(Icons.warning_amber, color: kAccent),
                title: Text('Máy chưa có giọng đọc tiếng Việt'),
                subtitle: Text('Vào Cài đặt điện thoại > Quản lý chung > Chuyển văn bản thành '
                    'giọng nói, chọn "Dịch vụ giọng nói của Google" và tải dữ liệu Tiếng Việt.'),
              ),
            ListTile(
              title: const Text('Nhắc theo'),
              trailing: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Quãng đường')),
                  ButtonSegment(value: false, label: Text('Thời gian')),
                ],
                selected: {s.announceByKm},
                onSelectionChanged: (v) => s.update((x) => x.announceByKm = v.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: s.announceByKm
                    ? [0.5, 1.0, 2.0, 5.0, 10.0]
                        .map((k) => ChoiceChip(
                              label: Text('${k == k.roundToDouble() ? k.round() : k} km'
                                  .replaceAll('.', ',')),
                              selected: s.announceKm == k,
                              onSelected: (_) => s.update((x) => x.announceKm = k),
                            ))
                        .toList()
                    : [5, 10, 15, 30]
                        .map((m) => ChoiceChip(
                              label: Text('$m phút'),
                              selected: s.announceMin == m,
                              onSelected: (_) => s.update((x) => x.announceMin = m),
                            ))
                        .toList(),
              ),
            ),
            ListTile(
              title: const Text('Tốc độ đọc'),
              trailing: Text(s.voiceRate <= 0.4
                  ? 'Chậm'
                  : s.voiceRate >= 0.6
                      ? 'Nhanh'
                      : 'Vừa'),
            ),
            Slider(
              min: 0.3,
              max: 0.7,
              divisions: 4,
              value: s.voiceRate,
              onChanged: (v) => s.update((x) => x.voiceRate = v),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OutlinedButton.icon(
                onPressed: () => Voice.say(
                    'Xin chào! Quãng đường 5 ki lô mét. Thời gian 15 phút. '
                    'Tốc độ trung bình 20 ki lô mét trên giờ.',
                    force: true),
                icon: const Icon(Icons.record_voice_over),
                label: const Text('Nghe thử'),
              ),
            ),
            _head('An toàn'),
            SwitchListTile(
              title: Text('Cảnh báo vượt tốc độ (${s.mode.label.toLowerCase()})'),
              subtitle: Text('Nhắc khi chạy quá ${s.limit.round()} km/h'),
              value: s.speedAlert,
              onChanged: (v) => s.update((x) => x.speedAlert = v),
            ),
            if (s.speedAlert)
              Slider(
                min: 10,
                max: 120,
                divisions: 22,
                label: '${s.limit.round()} km/h',
                value: s.limit.clamp(10, 120).toDouble(),
                onChanged: (v) => s.update((x) => x.limit = v),
              ),
            SwitchListTile(
              title: const Text('Tự tạm dừng khi dừng xe'),
              subtitle: const Text('Không tính thời gian chờ đèn đỏ'),
              value: s.autoPause,
              onChanged: (v) => s.update((x) => x.autoPause = v),
            ),
            SwitchListTile(
              title: const Text('Nhắc uống nước mỗi 20 phút'),
              value: s.hydrate,
              onChanged: (v) => s.update((x) => x.hydrate = v),
            ),
            SwitchListTile(
              title: const Text('Giữ màn hình luôn sáng khi ghi'),
              subtitle: const Text('Tắt đi để tiết kiệm pin; ứng dụng vẫn ghi khi tắt màn hình'),
              value: s.keepScreenOn,
              onChanged: (v) => s.update((x) => x.keepScreenOn = v),
            ),
            _head('Thử nghiệm'),
            ListTile(
              leading: const Icon(Icons.auto_awesome, color: kAccent),
              title: const Text('Tạo chuyến mẫu'),
              subtitle: const Text('Một vòng đạp xe ~12 km quanh vị trí của bạn, để thử chia sẻ '
                  'mà không cần ra đường. Xoá được trong Lịch sử.'),
              onTap: _demo,
            ),
          ]),
        );
      },
    );
  }
}
