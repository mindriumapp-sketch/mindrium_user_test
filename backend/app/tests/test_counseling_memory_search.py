from copy import deepcopy
from datetime import datetime, timedelta, timezone

from fastapi.testclient import TestClient
from core.security import get_current_user_id
from core.counseling_memory import memory_terms, transcript_terms, summary_terms, matching_messages, search_pipeline
from db.mongo import get_db
from main import app


def test_index_terms_and_excerpts_use_user_statements_not_assistant_suggestions():
    messages = [
        {'sequence': 0, 'role': 'user', 'text': '학회에서 지도교수님 질문이 걱정돼요.'},
        {'sequence': 1, 'role': 'assistant', 'text': '비행기 여행도 연습해 보세요.'},
        {'sequence': 2, 'role': 'user', 'text': '친구와 다투고 속상했어요.'},
    ]
    terms = transcript_terms(messages)
    assert '학회' in terms and '지도' in terms
    assert '비행' not in terms
    assert memory_terms('불안 때문에 요즘 걱정돼요') == []
    assert matching_messages(messages, ['학회']) == messages[:2]
    assert matching_messages(messages, ['비행']) == []
    assert summary_terms({'core_thought': '학회 발표가 걱정된다'}) == ['발표', '학회']


def test_pipeline_matches_all_dates_and_has_account_scope_and_legacy_fallback():
    for raw in (False, True):
        pipeline = search_pipeline('user-a', ['학회'], 'current', 5, transcript=raw)
        match = pipeline[0]['$match']
        assert match['user_id'] == 'user-a'
        assert match['session_id'] == {'$ne': 'current'}
        assert match['$or'][0] == {'memory_terms': {'$in': ['학회']}}
        assert match['$or'][1]['memory_terms'] == {'$exists': False}
        assert 'last_message_at' not in match and 'ended_at' not in match
        assert list(pipeline[2]['$sort'])[0] == '_memory_score'
        assert pipeline[-1] == {'$limit': 5}
        if raw:
            assert match['$or'][1]['$or'][0]['messages']['$elemMatch']['role'] == 'user'


class SearchCollection:
    def __init__(self, docs, raw):
        self.docs, self.raw = docs, raw
        self.pipeline = None

    def aggregate(self, pipeline, maxTimeMS):
        self.pipeline = pipeline
        match = pipeline[0]['$match']
        terms = match['$or'][0]['memory_terms']['$in']
        matches = []
        for doc in self.docs:
            if doc['user_id'] != match['user_id']:
                continue
            if doc['session_id'] == match.get('session_id', {}).get('$ne'):
                continue
            indexed = transcript_terms(doc['messages']) if self.raw else summary_terms(doc)
            score = len(set(indexed).intersection(terms))
            if score:
                matches.append((score, doc))
        date_key = 'last_message_at' if self.raw else 'ended_at'
        matches.sort(key=lambda pair: (pair[0], pair[1][date_key]), reverse=True)
        selected = [deepcopy(doc) for _, doc in matches[:pipeline[-1]['$limit']]]
        assert maxTimeMS == 2000
        async def iterate():
            for doc in selected:
                yield doc
        return iterate()

    async def find_one(self, query, projection=None):
        return next((d for d in self.docs if all(d.get(k) == v for k, v in query.items())), None)


def test_search_returns_older_summary_and_middle_of_old_transcript_with_no_summary():
    now = datetime.now(timezone.utc)
    summaries = [dict(user_id='user-a', session_id=f'recent-{i}', week=4,
                      completion_status='completed', core_thought='친구 관계가 걱정돼요', ended_at=now-timedelta(days=i))
                 for i in range(15)]
    summaries += [dict(user_id='user-a', session_id='ancient-summary', week=1,
                      completion_status='completed', core_thought='학회에서 질문을 받을까 걱정돼요', ended_at=now-timedelta(days=400))]
    messages = [dict(message_id=f'm{i}', sequence=i, role='user' if i % 2 == 0 else 'assistant',
                     text='다른 주제의 대화입니다.', created_at=now) for i in range(250)]
    messages[30]['text'] = '학회에서 지도교수님 질문이 걱정돼요.'
    old = dict(user_id='user-a', session_id='ancient-raw', week=1, messages=messages,
               last_message_at=now-timedelta(days=400))
    raw = [old, dict(old, user_id='user-b', session_id='foreign'), dict(old, session_id='current')]
    summary_collection = SearchCollection(summaries, False)
    raw_collection = SearchCollection(raw, True)
    app.dependency_overrides[get_db] = lambda: {'counseling_sessions': summary_collection, 'counseling_transcripts': raw_collection}
    app.dependency_overrides[get_current_user_id] = lambda: 'user-a'
    try:
        client = TestClient(app)
        body = {'query': '학회 질문이 걱정돼요.', 'exclude_session_id': 'current'}
        response = client.post('/counseling-sessions/memory/search', json=body)
        assert response.status_code == 200
        result = response.json()
        assert [s['session_id'] for s in result['sessions']] == ['ancient-summary']
        assert [s['session_id'] for s in result['transcripts']] == ['ancient-raw']
        assert result['transcripts'][0]['completion_status'] == 'unknown'
        assert [m['sequence'] for m in result['transcripts'][0]['messages']] == [30, 31]
        assert client.post('/counseling-sessions/memory/search', json={'query': '불안 걱정'}).json() == {'sessions': [], 'transcripts': []}
        assert client.post('/counseling-sessions/memory/search', json=dict(body, limit=11)).status_code == 422
    finally:
        app.dependency_overrides.clear()
    assert TestClient(app).post('/counseling-sessions/memory/search', json={'query': '학회'}).status_code == 401
