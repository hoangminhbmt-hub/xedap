import 'dart:async';

import 'package:flutter/material.dart';

import '../forecast.dart' show two;
import '../forecast_reminder.dart';
import '../guard.dart';
import '../widgets.dart';

/// Màn báo thức đạp xe (hiện cả khi máy khoá): giờ, dự báo, nút Tắt / Báo lại 5 phút
class BikeAlarmScreen extends StatefulWidget {
  final String title, body;
  final int? id;
  const BikeAlarmScreen({
    super.key,
    required this.title,
    required this.body,
    this.id,
  });
  @override
  State<BikeAlarmScreen> createState() => _BikeAlarmScreenState();
}

class _BikeAlarmScreenState extends State<BikeAlarmScreen> {
  late final Timer _clock;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  Future<void> _off() async {
    await stopAlarm(widget.id);
    await Guard.alarmDone();
    if (mounted) Navigator.pop(context);
    await speakForecast(widget.body);
  }

  Future<void> _snooze() async {
    await stopAlarm(widget.id);
    await snoozeAlarm(widget.title, widget.body);
    await Guard.alarmDone();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false, // phải bấm Tắt hoặc Báo lại
    child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FittedBox(
                child: Text(
                  '${_now.hour}:${two(_now.minute)}',
                  style: const TextStyle(
                    fontSize: 96,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: kAccent,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  child: Text(
                    widget.body,
                    style: const TextStyle(fontSize: 20, height: 1.35),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 72,
                child: FilledButton(
                  onPressed: _off,
                  style: FilledButton.styleFrom(backgroundColor: kStart),
                  child: const Text(
                    'Tắt – đọc dự báo',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: Colors.black,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 60,
                child: OutlinedButton(
                  onPressed: _snooze,
                  child: const Text(
                    'Báo lại sau 5 phút',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
