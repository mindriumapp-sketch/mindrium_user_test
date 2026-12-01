/// 기록 내용의 해석과 앱에서 기록을 열어 보는 방법을 구분한다.
bool isAppUsageQuestion(String text) {
  final namesAppFeature = RegExp(
    r'일기|기록|앱|어플|기능|화면|메뉴|설정|알림|위젯|리포트|보관함|탭|버튼|마인드리움',
  ).hasMatch(text);
  if (!namesAppFeature) return false;
  return RegExp(
    r'어떻게\s*.{0,12}(보|봐|볼|확인|찾|열|들어|읽|작성|쓰|써|수정|삭제|설정|사용|이용|추가|바꾸|바꿔)'
    r'|어디(서|에|로)?\s*.{0,12}(볼|보|봐|확인|찾|있|들어|열)'
    r'|(보는|읽는|확인하는|작성하는|쓰는|수정하는|삭제하는)\s*(법|방법)'
    r'|사용법|이용\s*방법'
    r'|(화면|메뉴|버튼|탭|경로).{0,10}(알려|어디|찾)',
  ).hasMatch(text);
}

bool isDiaryViewingQuestion(String text) {
  // 작성한/쓴/써 둔은 기존 일기를 설명한다. 새로 작성하려는 요청과 구분한다.
  final action = text.replaceAll(
    RegExp(r'(작성|기록)(해\s*둔|해\s*놓은|했던|된|한)|써\s*(둔|놓은)|썼던|쓴|적었던|적은'),
    '',
  );
  return isAppUsageQuestion(text) &&
      text.contains('일기') &&
      RegExp(r'보|봐|볼|읽|확인|찾|열|어디').hasMatch(action) &&
      !RegExp(r'작성|쓰는|써|수정|삭제').hasMatch(action);
}
