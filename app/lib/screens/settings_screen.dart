import 'package:flutter/material.dart';

import 'lock_screen.dart' show LockSettings;
import '../error_log.dart';
import '../guard.dart';
import '../heart.dart';
import '../link.dart';
import '../maintenance.dart';
import '../models.dart';
import '../settings.dart';
import '../sharing.dart';
import '../storage.dart';
import '../tracker.dart';
import '../voice.dart';
import '../widgets.dart';
import 'heart_screen.dart';
import 'link_screen.dart';
import 'maintenance_screen.dart';
import 'plan_box.dart';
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

  late final _phones = [
    for (var i = 0; i < 3; i++)
      TextEditingController(
        text: i < AppSettings.i.contacts.length
            ? AppSettings.i.contacts[i]
            : '',
      ),
  ];

  @override
  void dispose() {
    for (final c in _phones) {
      c.dispose();
    }
    super.dispose();
  }

  void _saveContacts() => AppSettings.i.update(
    (x) => x.contacts = _phones
        .map((c) => c.text.trim())
        .where((t) => t.isNotEmpty)
        .toList(),
  );

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _demo() async {
    final c = Tracker.i.current;
    final ride = c == null
        ? Sharing.demoRide(weight: AppSettings.i.weight)
        : Sharing.demoRide(
            lat: c.latitude,
            lng: c.longitude,
            weight: AppSettings.i.weight,
          );
    await RideStore.save(ride);
    if (!mounted) return;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => SummaryScreen(ride)));
  }

  Widget _head(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      t,
      style: const TextStyle(color: kAccent, fontWeight: FontWeight.w800),
    ),
  );

  /// Hàng nút chọn chiếm trọn bề ngang, chữ tự thu nhỏ cho vừa nút.
  /// Không đặt vào trailing của ListTile: chữ to thì nút chiếm hết chỗ, tiêu đề bị bóp dọc.
  Widget _choice<T>(
    Map<T, String> items,
    T value,
    void Function(AppSettings, T) set,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [
          for (final e in items.entries)
            ButtonSegment(
              value: e.key,
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(e.value, maxLines: 1, softWrap: false),
              ),
            ),
        ],
        selected: {value},
        onSelectionChanged: (v) => AppSettings.i.update((x) => set(x, v.first)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.i,
      builder: (context, _) {
        final s = AppSettings.i;
        return Scaffold(
          appBar: AppBar(title: const Text('Cài đặt')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              if (Link.cloud.ready) ...[
                _head('Dùng nhiều máy'),
                // trạng thái nằm dưới tiêu đề: chữ to thì không bóp dòng
                ValueListenableBuilder(
                  valueListenable: Link.view,
                  builder: (context, _, _) => ListTile(
                    leading: const Icon(Icons.devices_outlined),
                    title: const Text('Chuyến đi chung các máy'),
                    subtitle: Text(
                      linkState(),
                      style: const TextStyle(color: kAccent),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const LinkScreen()),
                    ),
                  ),
                ),
              ],
              _head('Phương tiện'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<VehicleMode>(
                  showSelectedIcon: false,
                  segments: [
                    for (final m in modesShown)
                      ButtonSegment(
                        value: m,
                        icon: Icon(modeIcon(m)),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(m.label, maxLines: 1, softWrap: false),
                        ),
                      ),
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
              ListTile(
                leading: const Icon(Icons.favorite, color: kDanger),
                title: const Text('Cảm biến tim'),
                subtitle: Text(
                  Heart.i.paired
                      ? 'Dây đeo: ${s.hrName}'
                      : 'Nối dây đeo ngực để xem nhịp tim khi đạp, đi bộ',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const HeartScreen())),
              ),
              _head('Dự báo thời tiết'),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: PlanBox(),
              ),
              SwitchListTile(
                title: const Text('Đọc to lời nhắc dự báo'),
                subtitle: const Text(
                  'Đến giờ nhắc: chuông + đọc bằng giọng tiếng Việt (theo âm lượng loa)',
                ),
                value: s.fcVoice,
                onChanged: (v) => s.update((x) => x.fcVoice = v),
              ),
              const ListTile(
                dense: true,
                subtitle: Text(
                  'Bấm Đổi để chọn ngày đạp (hằng ngày hoặc một ngày cụ thể), giờ đạp, '
                  'ngày và giờ nhắc. Trong giờ đạp, trời tối không bị trừ điểm – chỉ nhắc bật đèn.',
                ),
              ),
              _head('Thông báo bằng giọng nói'),
              SwitchListTile(
                title: const Text('Bật giọng nói tiếng Việt'),
                subtitle: const Text(
                  'Phát qua tai nghe Bluetooth nếu đang kết nối',
                ),
                value: s.voice,
                onChanged: (v) => s.update((x) => x.voice = v),
              ),
              if (_hasVi == false)
                const ListTile(
                  leading: Icon(Icons.warning_amber, color: kAccent),
                  title: Text('Máy chưa có giọng đọc tiếng Việt'),
                  subtitle: Text(
                    'Vào Cài đặt điện thoại > Quản lý chung > Chuyển văn bản thành '
                    'giọng nói, chọn "Dịch vụ giọng nói của Google" và tải dữ liệu Tiếng Việt.',
                  ),
                ),
              if (s.mode.isWalk) ...[
                const ListTile(
                  title: Text('Đi bộ: đọc quãng đường mỗi'),
                  subtitle: Text('"Đã đi 600 mét. Thời gian 8 phút."'),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in const [0, 100, 200, 500])
                        ChoiceChip(
                          label: Text(m == 0 ? 'Tắt' : '$m m'),
                          selected: s.walkAnnounceM == m,
                          onSelected: (_) =>
                              s.update((x) => x.walkAnnounceM = m),
                        ),
                    ],
                  ),
                ),
              ] else ...[
                const ListTile(title: Text('Nhắc theo')),
                _choice(
                  const {true: 'Quãng đường', false: 'Thời gian'},
                  s.announceByKm,
                  (x, v) => x.announceByKm = v,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: s.announceByKm
                        ? [0.5, 1.0, 2.0, 5.0, 10.0]
                              .map(
                                (k) => ChoiceChip(
                                  label: Text(
                                    '${k == k.roundToDouble() ? k.round() : k} km'
                                        .replaceAll('.', ','),
                                  ),
                                  selected: s.announceKm == k,
                                  onSelected: (_) =>
                                      s.update((x) => x.announceKm = k),
                                ),
                              )
                              .toList()
                        : [5, 10, 15, 30]
                              .map(
                                (m) => ChoiceChip(
                                  label: Text('$m phút'),
                                  selected: s.announceMin == m,
                                  onSelected: (_) =>
                                      s.update((x) => x.announceMin = m),
                                ),
                              )
                              .toList(),
                  ),
                ),
              ],
              ListTile(
                title: const Text('Tốc độ đọc'),
                trailing: Text(
                  s.voiceRate <= 0.4
                      ? 'Chậm'
                      : s.voiceRate >= 0.6
                      ? 'Nhanh'
                      : 'Vừa',
                ),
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
                    force: true,
                  ),
                  icon: const Icon(Icons.record_voice_over),
                  label: const Text('Nghe thử'),
                ),
              ),
              ListTile(
                title: Text(
                  'Đọc địa danh khi sang địa bàn mới (${s.mode.label.toLowerCase()})',
                ),
                subtitle: const Text(
                  '"Bạn đang vào phường…", "Chào mừng đến tỉnh…"',
                ),
              ),
              _choice(
                const {0: 'Tắt', 1: 'Tỉnh/thành', 2: 'Phường/xã'},
                s.placeVoice,
                (x, v) => x.placeVoice = v,
              ),
              _head('Nhắc tắt app cho đỡ tốn pin'),
              const ListTile(
                title: Text('Nhắc khi app chạy không cần thiết quá'),
              ),
              for (final row in const [
                [0, 15],
                [30, 60],
              ])
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      for (final m in row) ...[
                        if (m != row.first) const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                              backgroundColor: s.offMin == m ? kStart : null,
                              foregroundColor: s.offMin == m
                                  ? Colors.black
                                  : Colors.white,
                            ),
                            onPressed: () => s.update((x) => x.offMin = m),
                            child: FittedBox(
                              child: Text(
                                m == 0 ? 'Tắt' : '$m phút',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (s.offMin > 0)
                SwitchListTile(
                  title: const Text('Đọc to lời nhắc'),
                  subtitle: s.voice
                      ? null
                      : const Text('Giọng nói đang tắt ở mục trên'),
                  value: s.offSay,
                  onChanged: (v) => s.update((x) => x.offSay = v),
                ),
              const ListTile(
                dense: true,
                subtitle: Text(
                  'Nhắc khi quên kết thúc chuyến, hoặc nối với xe mà không canh. '
                  'Đang đạp xe, đi bộ, canh xe thì không nhắc. '
                  'Từ 21 giờ đến 4 giờ chỉ hiện thông báo, không đọc to.',
                ),
              ),
              _head('An toàn'),
              if (!s.mode.isWalk)
                SwitchListTile(
                  title: Text(
                    'Cảnh báo vượt tốc độ (${s.mode.label.toLowerCase()})',
                  ),
                  subtitle: Text('Nhắc khi chạy quá ${s.limit.round()} km/h'),
                  value: s.speedAlert,
                  onChanged: (v) => s.update((x) => x.speedAlert = v),
                ),
              if (s.speedAlert && !s.mode.isWalk)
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
                subtitle: const Text(
                  'Tắt đi để tiết kiệm pin; ứng dụng vẫn ghi khi tắt màn hình',
                ),
                value: s.keepScreenOn,
                onChanged: (v) => s.update((x) => x.keepScreenOn = v),
              ),
              _head('Khoá ứng dụng'),
              const LockSettings(),
              _head('Phát hiện té ngã'),
              SwitchListTile(
                title: const Text('Bật phát hiện té ngã khi đang ghi chuyến'),
                subtitle: const Text(
                  'Va mạnh rồi dừng hẳn: đếm ngược 30 giây, không huỷ thì tự nhắn tin '
                  'vị trí cho người thân',
                ),
                value: s.crashOn,
                onChanged: (v) => s.update((x) => x.crashOn = v),
              ),
              const ListTile(title: Text('Độ nhạy')),
              _choice(
                const {0: 'Thấp', 1: 'Vừa', 2: 'Cao'},
                s.crashSens,
                (x, v) => x.crashSens = v,
              ),
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: TextField(
                    controller: _phones[i],
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText:
                          'Số người thân ${i + 1}${i == 0 ? ' (gọi khi bật tự gọi)' : ''}',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => _saveContacts(),
                  ),
                ),
              SwitchListTile(
                title: const Text('Tự gọi người thân 1 sau khi nhắn tin'),
                subtitle: const Text(
                  'Chỉ gọi được khi ứng dụng đang mở trên màn hình',
                ),
                value: s.autoCall,
                onChanged: (v) async {
                  s.update((x) => x.autoCall = v);
                  if (v)
                    await Guard.askPerms(['android.permission.CALL_PHONE']);
                },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final ok = await Guard.askPerms([
                          'android.permission.SEND_SMS',
                        ]);
                        _snack(
                          ok ? 'Đã cho phép gửi tin nhắn.' : 'Chưa có quyền gửi SMS – khi té ngã sẽ chỉ mở bảng chia sẻ vị trí.',
                        );
                      },
                      icon: const Icon(Icons.sms_outlined),
                      label: const Text('Cho phép gửi SMS'),
                    ),
                    OutlinedButton.icon(
                      onPressed: Tracker.i.testCrash,
                      icon: const Icon(Icons.science_outlined),
                      label: const Text('Thử cảnh báo'),
                    ),
                  ],
                ),
              ),
              _head('Bảo dưỡng'),
              ListenableBuilder(
                listenable: Maintenance.i,
                builder: (context, _) {
                  final due = [
                    ...Maintenance.i
                        .dueItems(VehicleMode.bike)
                        .map((m) => '${m.name} (xe đạp)'),
                    ...Maintenance.i
                        .dueItems(VehicleMode.moto)
                        .map((m) => '${m.name} (xe máy)'),
                  ];
                  return ListTile(
                    leading: Icon(
                      Icons.build_outlined,
                      color: due.isEmpty ? null : kDanger,
                    ),
                    title: const Text('Bảo dưỡng xe đạp, xe máy'),
                    subtitle: Text(
                      due.isEmpty
                          ? 'Đếm km từ lần thay gần nhất · chưa có gì đến hạn'
                          : 'Đến hạn: ${due.join(', ')}',
                      style: TextStyle(color: due.isEmpty ? null : kDanger),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const MaintenanceScreen(),
                      ),
                    ),
                  );
                },
              ),
              _head('Thử nghiệm'),
              ListTile(
                leading: const Icon(Icons.auto_awesome, color: kAccent),
                title: const Text('Tạo chuyến mẫu'),
                subtitle: const Text(
                  'Một vòng đạp xe ~12 km quanh vị trí của bạn, để thử chia sẻ '
                  'mà không cần ra đường. Xoá được trong Lịch sử.',
                ),
                onTap: _demo,
              ),
              ListTile(
                leading: const Icon(Icons.bug_report_outlined, color: kAccent),
                title: const Text('Nhật ký lỗi'),
                subtitle: const Text(
                  'Lỗi app gặp gần đây – sao chép gửi cho người sửa app',
                ),
                onTap: () => ErrorLog.show(context),
              ),
            ],
          ),
        );
      },
    );
  }
}
