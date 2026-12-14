import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';

class LeavePush extends StatefulWidget {
  const LeavePush({
    super.key,
    required this.session,
    required this.onMessage,
    required this.child,
  });

  final AttendanceSession session;
  final VoidCallback onMessage;
  final Widget child;

  @override
  State<LeavePush> createState() => _LeavePushState();
}

class _LeavePushState extends State<LeavePush> with WidgetsBindingObserver {
  static const _enabled = bool.fromEnvironment('ENABLE_FCM');

  StreamSubscription<String>? _registration;
  StreamSubscription<RemoteMessage>? _messages;
  bool _connecting = false;
  bool _registered = false;

  bool get _supported =>
      _enabled &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (!_supported) return;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_connect());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_registered) {
      unawaited(_connect());
    }
  }

  Future<void> _connect() async {
    if (_connecting) return;
    _connecting = true;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      if (!mounted) return;
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (!mounted ||
          (settings.authorizationStatus != AuthorizationStatus.authorized &&
              settings.authorizationStatus !=
                  AuthorizationStatus.provisional)) {
        return;
      }
      final isIos = defaultTargetPlatform == TargetPlatform.iOS;
      if (isIos && await messaging.getAPNSToken() == null) return;
      if (!mounted) return;
      _messages ??= FirebaseMessaging.onMessage.listen((message) {
        if (mounted && message.data['type'] == 'leave-review') {
          widget.onMessage();
        }
      }, onError: (Object _) {});
      _registration ??= messaging.onRegistered.listen(
        (installationId) async {
          if (!mounted) return;
          try {
            await widget.session.registerPushDevice(
              installationId,
              isIos ? 'iOS' : 'Android',
            );
            _registered = true;
          } on ApiFailure {
            _registered = false;
          }
        },
        onError: (Object _) {
          _registered = false;
        },
      );
      await messaging.register();
    } catch (_) {
      // Signing in and using attendance remain available if push cannot initialize.
      _registered = false;
    } finally {
      _connecting = false;
    }
  }

  @override
  void dispose() {
    if (_supported) WidgetsBinding.instance.removeObserver(this);
    unawaited(_registration?.cancel());
    unawaited(_messages?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
