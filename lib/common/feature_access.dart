/// 교육과 활동 기능의 접근 제한을 제어한다.
/// 사전 설문, 필수 권한, 위젯 연동, 로그인 보안 조건은 별도로 유지한다.
const bool featureLocksDisabled = bool.fromEnvironment(
  'DISABLE_FEATURE_LOCKS',
  defaultValue: true,
);

String authenticatedEntryRoute({
  required bool surveyCompleted,
  required String incompleteSurveyRoute,
}) => surveyCompleted ? '/home' : incompleteSurveyRoute;

bool canShowResolveAction({
  required String groupId,
  required double? averageSud,
}) {
  // 기본 그룹은 여러 일기가 공유하므로 해결 대상으로 사용하지 않는다.
  if (groupId.isEmpty || groupId == 'group_example') return false;
  return featureLocksDisabled || (averageSud != null && averageSud <= 3.0);
}
