import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'reminders.dart';
import 'storage.dart';
import 'store.dart';
import 'ui/common.dart';
import 'ui/history_screen.dart';
import 'ui/meds_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/today_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final phone = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  final store = Store(Storage(), phone ? LocalReminders() : NoReminders());
  runApp(PillApp(store: store, ready: store.start()));
}

class PillApp extends StatelessWidget {
  const PillApp({super.key, required this.store, required this.ready});
  final Store store;
  final Future<void> ready;

  @override
  Widget build(BuildContext context) => StoreScope(
    store: store,
    child: MaterialApp(
      title: 'Pill Reminder',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: FutureBuilder(
        future: ready,
        builder: (context, s) => s.connectionState == ConnectionState.done
            ? const Home()
            : const Scaffold(),
      ),
    ),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int _tab = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) unawaited(StoreScope.of(context).tick());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(StoreScope.of(context).refresh());
      _startTimer();
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: IndexedStack(
        index: _tab,
        children: const [
          TodayScreen(),
          MedsScreen(),
          HistoryScreen(),
          SettingsScreen(),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      height: 64,
      selectedIndex: _tab,
      onDestinationSelected: (i) => setState(() => _tab = i),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.today_outlined),
          selectedIcon: Icon(Icons.today),
          label: 'Today',
        ),
        NavigationDestination(
          icon: Icon(Icons.medication_outlined),
          selectedIcon: Icon(Icons.medication),
          label: 'Medications',
        ),
        NavigationDestination(
          icon: Icon(Icons.calendar_month_outlined),
          selectedIcon: Icon(Icons.calendar_month),
          label: 'History',
        ),
        NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: 'Settings',
        ),
      ],
    ),
  );
}
