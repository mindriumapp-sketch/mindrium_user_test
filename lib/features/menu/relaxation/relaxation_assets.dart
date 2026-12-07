/// 주차별 음원과 화면 안내 파일은 함께 선택해야 합니다.
class RelaxationAssets {
  final String mp3Asset;
  final String cueSheetAsset;

  const RelaxationAssets({required this.mp3Asset, required this.cueSheetAsset});

  static RelaxationAssets? forWeek(int? week) {
    if (week == null || week < 1 || week > 8) return null;
    return RelaxationAssets(
      mp3Asset: week == 4 ? 'week4_cue.mp3' : 'week$week.mp3',
      cueSheetAsset: 'assets/relaxation/cue_sheets/week${week}_cue_sheet.json',
    );
  }
}
