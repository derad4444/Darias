import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/services/notification_service.dart';
import 'auth_provider.dart';

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
});

final notificationPermissionProvider =
    FutureProvider<AuthorizationStatus>((ref) async {
  final service = ref.watch(notificationServiceProvider);
  return await service.getPermissionStatus();
});

/// ログイン状態が変わるたびにFCMトークンをFirestoreへ同期
final fcmTokenSyncProvider = Provider<void>((ref) {
  if (kIsWeb) return;
  final userId = ref.watch(currentUserIdProvider);
  if (userId != null) {
    Future.microtask(() => NotificationService().saveFcmToken(userId));
    // 通知設定を読み込む（運営からのお知らせのトピックを起動のたびに購読し直すため）
    Future.microtask(() => ref.read(notificationSettingsProvider));
  }
});

// ────────────────────────────────────────
// 通知設定モデル
// ────────────────────────────────────────

class NotificationSettings {
  final bool scheduleNotifications;
  final bool diaryNotifications;
  final bool announcementNotifications;

  const NotificationSettings({
    this.scheduleNotifications = true,
    this.diaryNotifications = true,
    this.announcementNotifications = true,
  });

  NotificationSettings copyWith({
    bool? scheduleNotifications,
    bool? diaryNotifications,
    bool? announcementNotifications,
  }) {
    return NotificationSettings(
      scheduleNotifications:
          scheduleNotifications ?? this.scheduleNotifications,
      diaryNotifications: diaryNotifications ?? this.diaryNotifications,
      announcementNotifications:
          announcementNotifications ?? this.announcementNotifications,
    );
  }
}

// ────────────────────────────────────────
// 通知設定プロバイダー
// ────────────────────────────────────────

final notificationSettingsProvider =
    StateNotifierProvider<NotificationSettingsNotifier, NotificationSettings>(
        (ref) {
  return NotificationSettingsNotifier(ref);
});

class NotificationSettingsNotifier
    extends StateNotifier<NotificationSettings> {
  final Ref _ref;

  static const _keySchedule = 'notification_schedule';
  static const _keyDiary = 'notification_diary';
  static const _keyAnnouncement = 'notification_announcement';
  // 運営からのお知らせの通知のトピック（サーバーの announcementPush.js が送る先）
  static const announcementTopic = 'announcements';

  NotificationSettingsNotifier(this._ref)
      : super(const NotificationSettings()) {
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    state = NotificationSettings(
      scheduleNotifications: prefs.getBool(_keySchedule) ?? true,
      diaryNotifications: prefs.getBool(_keyDiary) ?? true,
      announcementNotifications: prefs.getBool(_keyAnnouncement) ?? true,
    );
    // お知らせの通知は既定でオン。起動のたびに購読し直す（購読は何度しても同じ。Web は非対応）
    if (!kIsWeb && state.announcementNotifications) {
      _ref.read(notificationServiceProvider).subscribeToTopic(announcementTopic);
    }
  }

  Future<void> setAnnouncementNotifications(bool value) async {
    state = state.copyWith(announcementNotifications: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAnnouncement, value);
    if (kIsWeb) return;
    final service = _ref.read(notificationServiceProvider);
    if (value) {
      service.subscribeToTopic(announcementTopic);
    } else {
      service.unsubscribeFromTopic(announcementTopic);
    }
  }

  Future<void> setScheduleNotifications(bool value) async {
    state = state.copyWith(scheduleNotifications: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySchedule, value);
    final service = _ref.read(notificationServiceProvider);
    if (value) {
      service.subscribeToTopic('schedule');
    } else {
      service.unsubscribeFromTopic('schedule');
    }
  }

  Future<void> setDiaryNotifications(bool value) async {
    state = state.copyWith(diaryNotifications: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyDiary, value);

    final service = _ref.read(notificationServiceProvider);
    final userId = _ref.read(currentUserIdProvider);

    // Firestoreのフラグを更新（Cloud FunctionsのFCM送信可否に使用）
    if (userId != null) {
      await service.setDiaryNotificationsEnabled(userId, value);
    }

    // 古いローカル日記通知をキャンセル（FCMへ移行済み）
    await service.cancelDailyDiaryNotification();

    if (value) {
      service.subscribeToTopic('diary');
    } else {
      service.unsubscribeFromTopic('diary');
    }
  }
}
