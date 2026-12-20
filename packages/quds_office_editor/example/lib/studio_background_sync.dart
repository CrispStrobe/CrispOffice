import 'package:flutter/services.dart';
import 'package:quds_mail_transport/quds_mail_transport.dart';

/// Flutter platform-channel bridge connecting native iOS (`BGTaskScheduler` /
/// APNs) and Android (`WorkManager` / FCM) background wakeups to
/// [MailBackgroundSyncDispatcher].
final class StudioBackgroundSyncChannel implements MailBackgroundPlatformAdapter {
  StudioBackgroundSyncChannel({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel('crispoffice/background_sync');

  final MethodChannel _channel;

  /// Attaches incoming native `onBackgroundFetch` and `onPushWake` callbacks to
  /// [dispatcher].
  void attachDispatcher(MailBackgroundSyncDispatcher dispatcher) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onBackgroundFetch':
          final reports = await dispatcher.handleWake(
            const MailPushWakePayload(platform: 'background_fetch'),
          );
          return reports.any((r) => r.changedCount > 0);
        case 'onPushWake':
          final args = (call.arguments as Map?)?.cast<String, Object?>() ?? const {};
          final reports = await dispatcher.handleWake(
            MailPushWakePayload(
              platform: args['platform'] as String? ?? 'push',
              accountId: args['accountId'] as String?,
              folderId: args['folderId'] as String?,
              providerHint: args['providerHint'] as String?,
            ),
          );
          return reports.any((r) => r.succeeded);
        default:
          return null;
      }
    });
  }

  @override
  Future<bool> registerPeriodicSync(MailBackgroundSyncSchedule schedule) async {
    try {
      final ok = await _channel.invokeMethod<bool>('registerPeriodicSync', {
        'taskIdentifier': schedule.taskIdentifier,
        'minimumIntervalSeconds': schedule.minimumInterval.inSeconds,
        'requiresNetwork': schedule.requiresNetwork,
        'requiresCharging': schedule.requiresCharging,
      });
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> cancelPeriodicSync(String taskIdentifier) async {
    try {
      await _channel.invokeMethod<void>('cancelPeriodicSync', {
        'taskIdentifier': taskIdentifier,
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  @override
  Future<String?> registerPushToken() async {
    try {
      return await _channel.invokeMethod<String>('registerPushToken');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
