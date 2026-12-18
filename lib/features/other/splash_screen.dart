import 'package:gad_app_team/common/feature_access.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:gad_app_team/data/daycounter.dart';
import 'package:gad_app_team/data/user_provider.dart';
import 'package:gad_app_team/data/today_task_provider.dart';
import 'package:gad_app_team/features/auth/system_use_notice.dart';
import 'package:gad_app_team/data/storage/token_storage.dart';
import 'package:gad_app_team/data/storage/auth_session_storage.dart';
import 'package:gad_app_team/data/api/api_error_messages.dart';
import 'package:gad_app_team/common/constants.dart';
import 'package:dio/dio.dart';

/// 앱 실행 시 처음 보여지는 스플래시 화면
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  bool _transitionScheduled = false;
  late Future<bool> _initFuture;

  /// 앱 초기화:
  /// - 토큰 조회
  /// - 있으면 /users/me + /users/me/progress 로딩
  /// - UserDayCounter + TodayTask까지 세팅
  Future<bool> _initApp() async {
    final tokens = TokenStorage();
    final generation = TokenStorage.generation;

    final userProvider = context.read<UserProvider>();
    final dayCounter = context.read<UserDayCounter>();
    final todayTaskProvider = context.read<TodayTaskProvider>();

    // 항상 가장 먼저: 모든 관련 Provider를 깨끗한 상태로 리셋
    userProvider.reset();
    todayTaskProvider.reset();
    dayCounter.reset();

    final access = await tokens.access;
    if (access == null) return false;

    try {
      // 1) /users/me + /users/me/progress + value-goal + dayCounter 세팅
      await userProvider.loadUserData(dayCounter: dayCounter);
      await todayTaskProvider.loadTodayTask();

      if (!mounted || generation != TokenStorage.generation) return false;
      if (!userProvider.isUserLoaded || userProvider.authenticatedUserId.trim().isEmpty) {
        throw const _SplashInitException('사용자 정보를 불러오지 못했습니다. 다시 시도해 주세요.');
      }
      final savedEmail = await AuthSessionStorage().email;
      await tokens.saveIdentity(
        expectedGeneration: generation,
        uid: userProvider.userId,
        patientId: userProvider.patientId,
        email: savedEmail != null && savedEmail.isNotEmpty ? savedEmail : userProvider.userEmail,
      );
      return generation == TokenStorage.generation;
    } catch (e) {
      if (generation != TokenStorage.generation) return false;
      if (e is DioException && ApiErrorMessages.isNetworkFailure(e)) {
        throw _SplashInitException(ApiErrorMessages.fromDioException(e));
      }
      rethrow;
    }
  }

  @override
  void initState() {
    super.initState();
    _initFuture = _initApp();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _initFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          final message =
              error is _SplashInitException
                  ? error.message
                  : ApiErrorMessages.unknownError;
          return _buildErrorUI(message);
        }

        // 아직 로딩 중
        if (!snapshot.hasData) {
          return _buildSplashUI();
        }

        // 로딩 끝난 뒤 화면 전환
        if (_transitionScheduled) return _buildSplashUI();
        _transitionScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
          final isLoggedIn = snapshot.data ?? false;

          if (!isLoggedIn) {
            // 토큰 없음 또는 초기화 실패 → 로그인 화면
            Navigator.pushReplacementNamed(context, '/login');
            return;
          }

          // 토큰 있고, UserProvider에 loadUserData까지 끝난 상태
          final userProvider = context.read<UserProvider>();
          final generation = TokenStorage.generation;
          await const SystemUseNotice().showIfNeeded(context, userProvider.authenticatedUserId);
          if (!context.mounted || generation != TokenStorage.generation ||
              ModalRoute.of(context)?.isCurrent != true) {
            return;
          }
          final surveyDone = userProvider.surveyCompleted;

          Navigator.pushReplacementNamed(
            context,
            authenticatedEntryRoute(
              surveyCompleted: surveyDone,
              incompleteSurveyRoute: '/before_survey',
            ),
          );
        });

        // 전환되기 전까지는 스플래시 유지
        return _buildSplashUI();
      },
    );
  }

  void _retryInit() {
    setState(() {
      _initFuture = _initApp();
    });
  }

  Widget _buildSplashUI() {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Center(
            child: Column(
              children: [
                Image.asset('assets/image/logo.png', width: 100, height: 100),
                const SizedBox(height: AppSizes.space),
                const CircularProgressIndicator(color: AppColors.indigo),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(AppSizes.padding),
            child: Text(
              '걱정하지 마세요. 충분히 잘하고있어요.',
              style: TextStyle(
                fontSize: AppSizes.fontSize,
                color: Colors.black54,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorUI(String message) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/image/logo.png', width: 88, height: 88),
                const SizedBox(height: AppSizes.space),
                const Text(
                  '연결 상태를 확인해 주세요',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  style: const TextStyle(
                    fontSize: AppSizes.fontSize,
                    color: Colors.black54,
                    height: 1.45,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 22),
                FilledButton(onPressed: _retryInit, child: const Text('다시 시도')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SplashInitException implements Exception {
  const _SplashInitException(this.message);

  final String message;
}
