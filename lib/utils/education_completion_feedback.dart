import 'package:flutter/material.dart';

void showEducationCompletionSaveError(BuildContext context) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      showCloseIcon: true,
      content: Text('교육 완료 기록을 저장하지 못했어요. 네트워크를 확인한 뒤 완료 버튼을 다시 눌러 주세요.'),
    ),
  );
}
