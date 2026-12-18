import 'package:provider/provider.dart';

import '../data/daycounter.dart';
import '../data/storage/token_storage.dart';
import '../data/today_task_provider.dart';
import '../data/user_provider.dart';
import '../navigation/app_navigator_key.dart';

abstract final class SessionEnd {
  static const expiredMessage = '세션이 만료되었거나 종료되었습니다. 다시 로그인해 주세요.';

  static Future<void> expire(TokenStorage tokens, int generation) async {
    final ended = await tokens.clearSession(expectedGeneration: generation);
    if (ended == null || ended != TokenStorage.generation) return;
    final navigator = appNavigatorKey.currentState;
    if (navigator == null || !navigator.mounted) return;
    final context = navigator.context;
    if (!context.mounted) return;
    context.read<UserProvider>().reset();
    context.read<TodayTaskProvider>().reset();
    context.read<UserDayCounter>().reset();
    navigator.pushNamedAndRemoveUntil('/login', (_) => false, arguments: expiredMessage);
  }
}
