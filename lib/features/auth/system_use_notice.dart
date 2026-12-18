import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SystemUseNotice {
  const SystemUseNotice({
    this.version = 'draft-1',
    this.storage = const FlutterSecureStorage(),
  });

  static const message =
      '이 앱은 승인된 임상 연구 참여자용입니다. 본인 계정으로 사용해 주세요. '
      '문의는 연구 담당자에게 연락해 주세요.';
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
            child: Text('$message\n\n개발용 초안 · 제출 문구 승인 대기'),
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
