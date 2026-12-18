import 'package:gad_app_team/data/daycounter.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/data/today_task_provider.dart';
import 'package:gad_app_team/data/user_provider.dart';

/// 로그인·가입 성공 후 공통 세션 저장 및 초기 데이터 로딩.
class AuthSessionHelper {
  AuthSessionHelper._();

  static Future<void> completeSession({
    required UserProvider userProvider,
    required UserDayCounter dayCounter,
    required TodayTaskProvider todayTaskProvider,
    required String email,
  }) async {
    final generation = TokenStorage.generation;
    await userProvider.loadUserData(dayCounter: dayCounter);
    if (generation != TokenStorage.generation) return;
    if (!userProvider.isUserLoaded || userProvider.authenticatedUserId.trim().isEmpty) {
      throw StateError('Authenticated profile unavailable');
    }
    await todayTaskProvider.loadTodayTask();
    if (generation != TokenStorage.generation) return;

    await TokenStorage().saveIdentity(
      expectedGeneration: generation,
      uid: userProvider.userId,
      patientId: userProvider.patientId,
      email: userProvider.userEmail.isNotEmpty ? userProvider.userEmail : email,
    );
  }
}
