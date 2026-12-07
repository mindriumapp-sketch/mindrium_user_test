import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gad_app_team/app.dart';
import 'package:gad_app_team/features/menu/relaxation/cue_sheet_practice_player.dart';
import 'package:gad_app_team/features/menu/relaxation/relaxation_assets.dart';
import 'package:gad_app_team/features/menu/relaxation/relaxation_noti.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('1~8주차 음원과 안내 이미지가 실제 앱 번들에 포함된다', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final bundled = manifest.listAssets().toSet();
    for (var week = 1; week <= 8; week++) {
      final assets = RelaxationAssets.forWeek(week)!;
      expect(bundled, contains('assets/relaxation/${assets.mp3Asset}'));
      expect(bundled, contains(assets.cueSheetAsset));
      final cues =
          jsonDecode(await rootBundle.loadString(assets.cueSheetAsset)) as List;
      expect(cues, isNotEmpty);
      for (final cue in cues.cast<Map<String, dynamic>>()) {
        final image = cue['image_asset'];
        if (image is String && image.isNotEmpty && image != 'caption_only') {
          expect(bundled, contains(image), reason: '$week주차 이미지 누락');
        }
      }
    }
    expect(RelaxationAssets.forWeek(4)!.mp3Asset, 'week4_cue.mp3');
  });

  test('모든 캐릭터 변화 이미지와 7주차 이미지가 번들에 포함된다', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final bundled = manifest.listAssets().toSet();
    for (var id = 1; id <= 20; id++) {
      for (final suffix in ['', '_mid', '_last']) {
        expect(bundled, contains('assets/image/character$id$suffix.png'));
      }
    }
    expect(bundled, contains('assets/image/pink3.png'));
    expect(bundled, contains('assets/relaxation/noti.riv'));
  });

  test('유효하지 않은 주차는 이완 자료를 선택하지 않는다', () {
    for (final week in [null, 0, -1, 9, 34]) {
      expect(RelaxationAssets.forWeek(week), isNull);
    }
  });

  testWidgets('이전 호출처럼 안내 경로를 생략해도 모든 주차가 현재 재생 화면으로 연결된다', (tester) async {
    for (final route in ['/relaxation_education', '/relaxation_noti']) {
      for (var week = 1; week <= 8; week++) {
        late Widget player;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('$route/$week'),
            onGenerateRoute:
                (_) => MaterialPageRoute<void>(
                  settings: RouteSettings(
                    arguments: {
                      'weekNumber': week,
                      'mp3Asset': 'week$week.mp3',
                      'riveAsset': 'week$week.riv',
                    },
                  ),
                  builder: (context) {
                    final app = const MyApp().build(context) as MaterialApp;
                    player = app.routes![route]!(context);
                    return const SizedBox();
                  },
                ),
          ),
        );
        final assets = RelaxationAssets.forWeek(week)!;
        if (route == '/relaxation_education') {
          expect(player, isA<CueSheetEducationPlayer>());
          final education = player as CueSheetEducationPlayer;
          expect(education.mp3Asset, assets.mp3Asset);
          expect(education.cueSheetAsset, assets.cueSheetAsset);
        } else {
          expect(player, isA<CueSheetNotiPlayer>());
          final review = player as CueSheetNotiPlayer;
          expect(review.mp3Asset, assets.mp3Asset);
          expect(review.cueSheetAsset, assets.cueSheetAsset);
        }
      }
    }
  });

  testWidgets('주차 없는 일반 이완 알림은 기존 noti 자료를 유지한다', (tester) async {
    late Widget player;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            final app = const MyApp().build(context) as MaterialApp;
            player = app.routes!['/relaxation_noti']!(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(player, isA<NotiPlayer>());
    expect((player as NotiPlayer).riveAsset, 'noti.riv');
  });
}
