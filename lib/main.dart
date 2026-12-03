import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account/account.dart';
import 'app/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initAccounts(); // optional membership; the app works without it
  runApp(const ProviderScope(child: WanoMapsApp()));
}
