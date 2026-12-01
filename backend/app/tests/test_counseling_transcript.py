from copy import deepcopy

from fastapi.testclient import TestClient

from core.security import get_current_user_id
from db.mongo import get_db
from main import app


class Transcripts:
    def __init__(self):
        self.docs = []

    def match(self, doc, query):
        for k, v in query.items():
            if isinstance(v, dict):
                if '$gt' in v and not doc.get(k, 0) > v['$gt']:
                    return False
                if '$ne' in v and doc.get(k) == v['$ne']:
                    return False
            elif doc.get(k) != v:
                return False
        return True

    def find(self, query):
        docs = [deepcopy(d) for d in self.docs if self.match(d, query)]
        class Cursor:
            def sort(self, field, direction):
                docs.sort(key=lambda d: d[field], reverse=direction < 0)
                return self
            def limit(self, limit):
                self.items = docs[:limit]
                return self
            def __aiter__(self):
                async def iterate():
                    for d in self.items:
                        yield d
                return iterate()
        return Cursor()

    async def update_one(self, query, update, upsert):
        if not any(self.match(d, query) for d in self.docs):
            self.docs.append(deepcopy(update['$setOnInsert']))

    async def find_one(self, query, projection=None):
        return deepcopy(next((d for d in self.docs if self.match(d, query)), None))

    async def find_one_and_update(self, query, update, return_document):
        for doc in self.docs:
            if self.match(doc, query):
                doc.update(deepcopy(update['$set']))
                return deepcopy(doc)
        return None


def batch():
    return {'user_id': 'user-a', 'week': 4, 'messages': [
        {'message_id': 'user-1', 'sequence': 0, 'role': 'user',
         'text': '발표가 걱정돼요', 'created_at': '2026-11-30T00:00:01.123456Z'},
        {'message_id': 'reply-1', 'sequence': 1, 'role': 'assistant',
         'text': '어떤 순간이 걱정되나요?', 'created_at': '2026-11-30T00:00:02Z'},
        {'message_id': 'user-2', 'sequence': 2, 'role': 'user',
         'text': '말이 막힐 때요', 'created_at': '2026-11-30T00:00:03Z'},
        {'message_id': 'reply-2', 'sequence': 3, 'role': 'assistant',
         'text': '그 순간 어떤 생각이 드나요?', 'created_at': '2026-11-30T00:00:04Z'},
    ]}


def test_transcript_requires_authentication():
    client = TestClient(app)
    assert client.put('/counseling-sessions/session/transcript', json=batch()).status_code == 401
    assert client.get('/counseling-sessions/session/transcript').status_code == 401


def test_first_utterance_and_multiturn_use_one_document_and_stale_requests_do_not_truncate():
    collection = Transcripts()
    app.dependency_overrides[get_db] = lambda: {'counseling_transcripts': collection}
    app.dependency_overrides[get_current_user_id] = lambda: 'user-a'
    try:
        client = TestClient(app)
        url = '/counseling-sessions/session/transcript'
        payload = batch()
        first = {**payload, 'messages': payload['messages'][:1]}
        assert client.put(url, json=first).status_code == 200
        record = client.get(url).json()
        assert record['message_count'] == 1
        assert record['started_at'] == payload['messages'][0]['created_at']
        # MongoDB가 반환하는 naive UTC와 millisecond 정밀도를 흉내 낸다.
        for m in collection.docs[0]['messages']:
            m['created_at'] = m['created_at'].replace(tzinfo=None, microsecond=123000)
        assert client.put(url, json=payload).status_code == 200
        assert client.put(url, json=payload).status_code == 200
        assert client.put(url, json=first).status_code == 200
        assert len(collection.docs) == 1
        record = client.get(url).json()
        assert record['message_count'] == 4
        assert record['turn_count'] == 2
        assert [m['role'] for m in record['messages']] == ['user', 'assistant', 'user', 'assistant']
        assert record['messages'][0]['text'] == payload['messages'][0]['text']
        payload['messages'][0]['text'] = '덮어쓰기 시도'
        assert client.put(url, json=payload).status_code == 409
        assert client.get(url).json()['messages'][0]['text'] != '덮어쓰기 시도'
        app.dependency_overrides[get_current_user_id] = lambda: 'user-b'
        assert client.get(url).status_code == 404
        assert client.put(url, json=batch()).status_code == 403
        second = batch()
        second['user_id'] = 'user-b'
        assert client.put(url, json=second).status_code == 200
        assert len(collection.docs) == 2
        second_url = '/counseling-sessions/next-session/transcript'
        assert client.put(second_url, json=second).status_code == 200
        assert len(collection.docs) == 3
    finally:
        app.dependency_overrides.clear()


def test_greeting_only_invalid_role_and_non_contiguous_sequence_are_rejected():
    app.dependency_overrides[get_current_user_id] = lambda: 'user-a'
    app.dependency_overrides[get_db] = lambda: {}
    try:
        client = TestClient(app)
        url = '/counseling-sessions/session/transcript'
        payload = batch()
        payload['messages'][0]['role'] = 'assistant'
        assert client.put(url, json=payload).status_code == 422
        payload['messages'][0]['role'] = 'system'
        assert client.put(url, json=payload).status_code == 422
        payload = batch()
        payload['messages'][1]['sequence'] = 0
        assert client.put(url, json=payload).status_code == 422
    finally:
        app.dependency_overrides.clear()


def test_recent_transcripts_scope_account_exclude_current_and_keep_summary_status():
    collection = Transcripts()
    summaries = Transcripts()
    summaries.docs = [
        {'user_id': 'user-a', 'session_id': 'old', 'completion_status': 'completed'},
        {'user_id': 'user-b', 'session_id': 'no-summary', 'completion_status': 'completed'},
    ]
    app.dependency_overrides[get_db] = lambda: {
        'counseling_transcripts': collection, 'counseling_sessions': summaries,
    }
    app.dependency_overrides[get_current_user_id] = lambda: 'user-a'
    try:
        client = TestClient(app)
        for sid in ['old', 'no-summary', 'current']:
            assert client.put(f'/counseling-sessions/{sid}/transcript', json=batch()).status_code == 200
        foreign = deepcopy(collection.docs[0])
        foreign['user_id'] = 'user-b'
        collection.docs.append(foreign)
        result = client.get('/counseling-sessions/transcripts?exclude_session_id=current').json()
        assert {r['session_id'] for r in result} == {'old', 'no-summary'}
        status = {r['session_id']: r['completion_status'] for r in result}
        assert status == {'old': 'completed', 'no-summary': 'unknown'}
        assert len(client.get('/counseling-sessions/transcripts?limit=1').json()) == 1
        assert client.get('/counseling-sessions/transcripts?limit=21').status_code == 422
        long = collection.docs[0]
        message = long['messages'][0]
        long['messages'] = [{**message, 'sequence': i, 'message_id': f'm{i}'} for i in range(205)]
        long['message_count'] = 205
        result = client.get('/counseling-sessions/transcripts').json()
        old = next(r for r in result if r['session_id'] == 'old')
        assert len(old['messages']) == 200
        assert old['messages'][0]['sequence'] == 0
        assert old['messages'][-1]['sequence'] == 204
        assert len(long['messages']) == 205
    finally:
        app.dependency_overrides.clear()
    assert TestClient(app).get('/counseling-sessions/transcripts').status_code == 401
