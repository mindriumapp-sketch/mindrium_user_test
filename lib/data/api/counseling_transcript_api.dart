import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../counseling/counseling_models.dart';
import '../counseling/transcript_history.dart';
import '../counseling/counseling_memory_search.dart';
import 'api_client.dart';

/// 계정과 서버별로 전송 대기 원문을 보관하고, 같은 순서로 재전송한다.
class CounselingTranscriptApi {
  final ApiClient client;
  final String userId;
  final Duration retryDelay;
  String? _verifiedSubject;
  static final Map<String, Future<void>> _storageQueues = {};
  static final Map<String, Future<void>> _sendQueues = {};

  CounselingTranscriptApi(
    this.client, {
    required this.userId,
    this.retryDelay = const Duration(seconds: 1),
  });

  String get _key => 'counseling_outbox:${client.baseUrl}:$userId';

  Future<bool> _sameAccount() async {
    final token = await client.tokens.access;
    if (token == null || userId.isEmpty) return false;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[1]))),
      );
      final subject = payload['sub'] as String?;
      if (subject == null) return false;
      if (_verifiedSubject == subject) return true;
      // JWT sub는 Mongo _id이며 앱의 user_id와 다르다.
      final me = await client.dio.get('/users/me');
      if (me.data['user_id'] != userId) return false;
      _verifiedSubject = subject;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<PreviousTranscript>> listRecent({String? excludeSessionId}) async {
    if (!await _sameAccount()) return [];
    final response = await client.dio.get(
      '/counseling-sessions/transcripts',
      queryParameters: {'limit': 10, if (excludeSessionId != null) 'exclude_session_id': excludeSessionId},
    );
    return (response.data as List)
        .map((value) => PreviousTranscript.fromJson(Map<String, dynamic>.from(value as Map)))
        .toList();
  }

  Future<CounselingMemorySearchResult> searchMemory(String query, {required String excludeSessionId}) async {
    if (!await _sameAccount()) return const CounselingMemorySearchResult();
    final response = await client.dio.post(
      '/counseling-sessions/memory/search',
      data: {'query': query.length > 800 ? query.substring(0, 800) : query, 'exclude_session_id': excludeSessionId, 'limit': 5},
    );
    if (!await _sameAccount()) return const CounselingMemorySearchResult();
    return CounselingMemorySearchResult.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  Future<void> _updatePending(void Function(Map<String, dynamic>) update) {
    final task = (_storageQueues[_key] ?? Future<void>.value()).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      final pending =
          raw == null
              ? <String, dynamic>{}
              : Map<String, dynamic>.from(jsonDecode(raw) as Map);
      update(pending);
      if (!await prefs.setString(_key, jsonEncode(pending))) {
        throw StateError('대화 전송 대기 기록을 저장하지 못했습니다.');
      }
    });
    _storageQueues[_key] = task.catchError((Object _) {});
    return task;
  }

  Future<void> save({
    required String sessionId,
    required int week,
    required List<CounselingMessage> messages,
  }) async {
    // 첫 사용자 발화 전의 인사는 세션 원문에 넣지 않는다.
    final firstUser = messages.indexWhere((message) => message.isUser);
    final conversation =
        firstUser < 0 ? <CounselingMessage>[] : messages.sublist(firstUser);
    final snapshot = <String, dynamic>{
      'week': week,
      'messages': [
        for (var i = 0; i < conversation.length; i++)
          {
            'message_id': conversation[i].id,
            'sequence': i,
            'role': conversation[i].role,
            'text': conversation[i].text,
            'created_at': conversation[i].createdAt.toUtc().toIso8601String(),
          },
      ],
    };
    try {
      // 네트워크 큐와 분리해 응답을 기다리는 동안에도 새 발화를 기기에 남긴다.
      await _updatePending((pending) {
        if (conversation.isNotEmpty) pending[sessionId] = snapshot;
      });
    } catch (e) {
      debugPrint('[CounselingTranscript] 기기 저장 실패: ${e.runtimeType}');
      return;
    }
    final task = (_sendQueues[_key] ?? Future<void>.value())
        .then((_) async {
          var pending = <String, dynamic>{};
          await _updatePending((value) => pending = Map.of(value));
          for (final id in pending.keys.toList()) {
            final body = Map<String, dynamic>.from(pending[id] as Map);
            // 이전 버전의 전송 대기 기록도 첫 사용자 발화부터 변환한다.
            final oldItems = body['messages'] as List;
            final start = oldItems.indexWhere((m) => m['role'] == 'user');
            final items = <Map<String, dynamic>>[
              if (start >= 0)
                for (var i = start; i < oldItems.length; i++)
                  {
                    ...Map<String, dynamic>.from(oldItems[i] as Map),
                    'sequence': i - start,
                  },
            ];
            var sent = false;
            for (var attempt = 0; attempt < 3; attempt++) {
              try {
                if (!await _sameAccount()) return;
                if (items.isNotEmpty) {
                  await client.dio.put(
                    '/counseling-sessions/${Uri.encodeComponent(id)}/transcript',
                    data: {
                      'user_id': userId,
                      'week': body['week'],
                      'messages': items,
                    },
                  );
                }
                sent = true;
                break;
              } catch (_) {
                if (attempt < 2) await Future<void>.delayed(retryDelay);
              }
            }
            if (!sent) return; // 다음 발화, 화면 이탈 또는 다음 상담에서 재전송한다.
            await _updatePending((latest) {
              // 전송 중 새 메시지가 추가됐으면 새 스냅샷을 지우지 않는다.
              if (jsonEncode(latest[id]) == jsonEncode(body)) latest.remove(id);
            });
          }
        })
        .catchError((Object e) {
          // 원문과 토큰을 콘솔에 남기지 않는다.
          debugPrint('[CounselingTranscript] 원문 저장 대기: ${e.runtimeType}');
        });
    _sendQueues[_key] = task;
    await task;
  }
}
