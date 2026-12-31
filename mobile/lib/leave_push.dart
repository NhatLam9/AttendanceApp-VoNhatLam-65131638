import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'attendance_api.dart';
import 'status_notification_dialog.dart';

const attendanceFcmEnabled = bool.fromEnvironment('ENABLE_FCM');
bool get supportsAttendanceFcm =>
    attendanceFcmEnabled &&
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

Future<FirebaseApp>? _firebaseInitialization;

Future<void> initializeAttendanceFirebase() async {
  if (Firebase.apps.isNotEmpty) return;
  final initialization = _firebaseInitialization ??= Firebase.initializeApp();
  try {
    await initialization;
  } finally {
    if (identical(_firebaseInitialization, initialization)) {
      _firebaseInitialization = null;
    }
  }
}

class ReviewNoticeScope extends InheritedNotifier<ValueNotifier<int>> {
  const ReviewNoticeScope({super.key, required ValueNotifier<int> unread, required super.child})
      : super(notifier: unread);
  static int unreadOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReviewNoticeScope>()?.notifier?.value ?? 0;
  static void readOne(BuildContext context) {
    if (!context.mounted) return;
    final unread = context.getInheritedWidgetOfExactType<ReviewNoticeScope>()?.notifier;
    if (unread != null && unread.value > 0) unread.value--;
  }
  static void clearUnread(BuildContext context) {
    if (!context.mounted) return;
    context.getInheritedWidgetOfExactType<ReviewNoticeScope>()?.notifier?.value = 0;
  }

}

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
  static const _pollEnabled = bool.fromEnvironment(
    'ENABLE_NOTICE_POLL',
    defaultValue: true,
  );
  static const _pollInterval = Duration(seconds: 10);

  StreamSubscription<String>? _registration;
  StreamSubscription<RemoteMessage>? _messages;
  bool _connecting = false;
  bool _registered = false;
  Timer? _reviewTimer;
  final _unread = ValueNotifier<int>(0);
  int? _lastReviewNotice;
  bool _checkingReview = false;
  bool _foreground = true;

  Future<void> _checkReview() async {
    if (!mounted || !_foreground || _checkingReview) return;
    _checkingReview = true;
    try {
      final summary = await widget.session.reviewNotificationSummary();
      if (!mounted) return;
      _unread.value = summary.unread;
      final latest = summary.latest;
      final previous = _lastReviewNotice;
      _lastReviewNotice = latest?.id ?? 0;
      if (latest != null && previous != null && latest.id > previous && !latest.isRead && _foreground) {
        final type = latest.isShiftReminder
            ? NotificationStatusType.info
            : NotificationStatusType.fromReviewMessage(latest.content);
        final isLeave = latest.requestCode?.startsWith('NP-') ?? false;
        await StatusNotificationDialog.show(
          context,
          type: type,
          title: latest.isShiftReminder ? latest.title : 'Đã xử lý',
          message: latest.content,
          code: latest.requestCode,
          messageIcon: latest.isShiftReminder
              ? Icons.access_time
              : isLeave
              ? (type == NotificationStatusType.rejected
                    ? Icons.event_busy_outlined
                    : Icons.event_available_outlined)
              : Icons.description_outlined,
        );
      }
    } catch (_) {
      // Optional notice must not interrupt employee workflows (including when offline).
    } finally {
      _checkingReview = false;
    }
  }

  bool get _supported => supportsAttendanceFcm;

  @override
  void initState() {
    super.initState();
    if (!_supported && !_pollEnabled) return;
    WidgetsBinding.instance.addObserver(this);
    if (_pollEnabled) {
      unawaited(_checkReview());
      _reviewTimer = Timer.periodic(
        _pollInterval,
        (_) => unawaited(_checkReview()),
      );
    }
    if (_supported) unawaited(_connect());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (_pollEnabled) unawaited(_checkReview());
      if (_supported && !_registered) unawaited(_connect());
    }
  }

  Future<void> _connect() async {
    if (_connecting) return;
    _connecting = true;
    try {
      await initializeAttendanceFirebase();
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
        if (!mounted) return;
        switch (message.data['type']) {
          case 'leave-review':
          case 'explanation-review':
          case 'shift-reminder':
          case 'shift-checkout-reminder':
            unawaited(_checkReview());
            break;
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
    if (_supported || _pollEnabled) WidgetsBinding.instance.removeObserver(this);
    _reviewTimer?.cancel();
    _unread.dispose();
    unawaited(_registration?.cancel());
    unawaited(_messages?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ReviewNoticeScope(unread: _unread, child: widget.child);
}
