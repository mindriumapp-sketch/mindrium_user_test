import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SystemUseNotice {
  const SystemUseNotice({
    this.version = '1',
    this.storage = const FlutterSecureStorage(),
  });

  static const message =
      'MindRium은 병원에서 의사의 처방을 받은 환자가 사용하는 앱입니다. 본인 계정으로 로그인하고, 다른 사람과 계정을 공유하지 마세요. '
      '앱 이용에 도움이 필요하면 처방받은 병원에 문의해 주세요.';
  final String version;
  final FlutterSecureStorage storage;

  Future<void> showIfNeeded(BuildContext context, String userId) async {
    final id = userId.trim();
    if (id.isEmpty) throw StateError('Authenticated user ID required');
    final key = 'system_use_notice.${base64Url.encode(utf8.encode(id))}';
    try {
      if (await storage.read(key: key) == version) return;
    } catch (_) {
      // If local storage is unavailable, show instead of assuming consent.
    }
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    final confirmed = await _show(context, requiredConfirmation: true);
    if (confirmed != true) return;
    try {
      await storage.write(key: key, value: version);
    } catch (_) {
      // The next authenticated entry will show the notice again.
    }
  }

  Future<void> reopen(BuildContext context) async {
    await _show(context, requiredConfirmation: false);
  }

  Future<bool?> _show(BuildContext context, {required bool requiredConfirmation}) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: !requiredConfirmation,
      builder: (context) => PopScope(
        canPop: !requiredConfirmation,
        child: AlertDialog(
          title: const Text('시스템 사용 고지'),
          content: const SingleChildScrollView(
            child: Text(message),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(requiredConfirmation ? '확인' : '닫기'),
            ),
          ],
        ),
      ),
    );
  }
}
