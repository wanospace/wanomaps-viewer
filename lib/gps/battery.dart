import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/i18n.dart';

const _power = MethodChannel('wanomaps/power');

/// True when Android lets WanoMaps run without battery optimisation (or on other platforms).
Future<bool> batteryUnrestricted() async {
  if (!Platform.isAndroid) return true;
  try {
    return await _power.invokeMethod<bool>('unrestricted') ?? true;
  } on PlatformException {
    return true;
  }
}

/// Opens the system dialog where the user allows or denies running without battery optimisation.
Future<void> askBatteryUnrestricted() async {
  try {
    await _power.invokeMethod<void>('ask');
  } on PlatformException {
    // no such settings screen on this phone
  }
}

/// Shown while battery optimisation is on: some phones then stop GPS with the screen locked.
class BatteryHint extends StatefulWidget {
  const BatteryHint({super.key});

  @override
  State<BatteryHint> createState() => _BatteryHintState();
}

class _BatteryHintState extends State<BatteryHint> {
  bool _restricted = false;
  late final _life = AppLifecycleListener(onResume: _check); // back from the system dialog

  @override
  void initState() {
    super.initState();
    _life;
    _check();
  }

  Future<void> _check() async {
    final ok = await batteryUnrestricted();
    if (mounted && _restricted == ok) setState(() => _restricted = !ok);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_restricted) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        leading: const Icon(Icons.battery_alert_outlined),
        title: Text(tr('Battery optimisation is on')),
        subtitle: Text(tr('Some phones stop GPS when the screen is locked. Allow WanoMaps to run without it if tracks or routes stop.')),
        trailing: TextButton(onPressed: askBatteryUnrestricted, child: Text(tr('Allow'))),
      ),
    );
  }
}
