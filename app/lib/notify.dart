import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'simulation.dart';

const _channelId = 'elevate_classify';
const _channelName = 'Transaction purpose';

final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

bool _ready = false;

Future<void> initNotifications() async {
  if (_ready) return;
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');
  await _plugin.initialize(
    settings: const InitializationSettings(android: android),
  );
  final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  // Simulation skips the system prompt so the UI can be walked unattended.
  if (!simulationMode) {
    await androidPlugin?.requestNotificationsPermission();
  }
  await androidPlugin?.createNotificationChannel(
    const AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: 'Asks you to set a purpose after M-PESA payments',
      importance: Importance.high,
    ),
  );
  _ready = true;
}

Future<void> notifyNeedsPurpose({
  required String party,
  required String amountLabel,
  int count = 1,
}) async {
  await initNotifications();
  final title = count > 1 ? '$count payments need a purpose' : 'Set a purpose';
  final body = count > 1
      ? 'Open Elevate to classify your latest M-PESA transactions'
      : '$amountLabel to $party — tap to choose a purpose';
  await _plugin.show(
    id: 7101,
    title: title,
    body: body,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Asks you to set a purpose after M-PESA payments',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
      ),
    ),
    payload: 'classify',
  );
}

Future<void> clearPurposeNotifications() => _plugin.cancel(id: 7101);

const _partnerChannelId = 'elevate_partners';
const _partnerChannelName = 'Partners';

Future<void> notifyPartnerSocial({
  required int cheers,
  required int nudges,
}) async {
  if (cheers <= 0 && nudges <= 0) return;
  await initNotifications();
  final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  await androidPlugin?.createNotificationChannel(
    const AndroidNotificationChannel(
      _partnerChannelId,
      _partnerChannelName,
      description: 'Cheers and gentle nudges from Elevate partners',
      importance: Importance.defaultImportance,
    ),
  );

  String title;
  String body;
  if (cheers > 0 && nudges > 0) {
    title = 'Partner activity';
    body =
        '$cheers cheer${cheers == 1 ? '' : 's'} and $nudges nudge${nudges == 1 ? '' : 's'} waiting in Together';
  } else if (cheers > 0) {
    title = cheers == 1 ? 'You got a cheer' : '$cheers new cheers';
    body = 'Open Together to see who celebrated with you';
  } else {
    title = nudges == 1 ? 'Gentle nudge' : '$nudges gentle nudges';
    body = 'A partner sent a friendly check-in — open Together';
  }

  await _plugin.show(
    id: 7201,
    title: title,
    body: body,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        _partnerChannelId,
        _partnerChannelName,
        channelDescription: 'Cheers and gentle nudges from Elevate partners',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        category: AndroidNotificationCategory.social,
      ),
    ),
    payload: 'partners',
  );
}
