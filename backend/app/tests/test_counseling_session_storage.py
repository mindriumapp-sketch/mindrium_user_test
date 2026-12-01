from copy import deepcopy
from datetime import datetime, timezone

from fastapi.testclient import TestClient
from core.counseling_session_storage import compact_session, REMOVED_SESSION_FIELDS
from core.security import get_current_user_id
from db.mongo import get_db
from main import app


def test_compact_removes_unused_and_empty_fields_and_deduplicates_identical_concern():
    original = {
        **{field: 'old' for field in REMOVED_SESSION_FIELDS},
        'main_concern': '문이 열렸을까 봐 걱정돼요.', 'core_thought': '문이 열렸을까 봐 걱정돼요',
        'alternative_thought': None, 'intervention_outcome': None, 'provenance_ids': [],
        'evidence_message_ids': {'main_concern': 'u1', 'core_thought': 'u1'},
        'session_id': 's', 'completion_status': 'interrupted',
    }
    compacted = compact_session(original)
    assert not set(REMOVED_SESSION_FIELDS).intersection(compacted)
    assert 'main_concern' not in compacted
    assert compacted['core_thought'] == original['core_thought']
    assert compacted['evidence_message_ids'] == {'core_thought': 'u1'}
    assert not {'alternative_thought', 'intervention_outcome', 'provenance_ids'}.intersection(compacted)
    assert original['main_concern']  # 원본 객체는 변경하지 않는다.


class Collection:
    def __init__(self):
        now = datetime.now(timezone.utc)
        self.doc = {'user_id': 'user-a', 'session_id': 's', 'completion_status': 'interrupted',
                    'created_at': now, **{field: 'old' for field in REMOVED_SESSION_FIELDS}}
        self.query = None

    async def find_one(self, query):
        assert query == {'user_id': 'user-a', 'session_id': 's'}
        return deepcopy(self.doc)

    async def find_one_and_update(self, query, update, upsert, return_document):
        self.query = query
        self.doc.update(deepcopy(update['$set']))
        for key in update['$unset']:
            self.doc.pop(key, None)
        return deepcopy(self.doc)


def test_upsert_ignores_old_client_fields_and_removes_existing_redundancy():
    collection = Collection()
    app.dependency_overrides[get_db] = lambda: {'counseling_sessions': collection}
    app.dependency_overrides[get_current_user_id] = lambda: 'user-a'
    try:
        client = TestClient(app)
        payload = {
            'session_id': 's', 'week': 4, 'completion_status': 'completed',
            'ended_at': datetime.now(timezone.utc).isoformat(),
            'main_concern': '문이 열렸을까 봐 걱정돼요.', 'core_thought': '문이 열렸을까 봐 걱정돼요.',
            'evidence_message_ids': {'main_concern': 'u1', 'core_thought': 'u1'},
            **{field: 'obsolete' for field in REMOVED_SESSION_FIELDS},
        }
        response = client.put('/counseling-sessions/s', json=payload)
        assert response.status_code == 200
        assert not set(REMOVED_SESSION_FIELDS).intersection(collection.doc)
        assert not set(REMOVED_SESSION_FIELDS).intersection(response.json())
        assert collection.doc['evidence_message_ids'] == {'core_thought': 'u1'}
        assert 'main_concern' not in collection.doc
        assert 'memory_terms' in collection.doc
        assert collection.query == {'user_id': 'user-a', 'session_id': 's'}
        before = deepcopy(collection.doc)
        payload['completion_status'] = 'interrupted'
        assert client.put('/counseling-sessions/s', json=payload).status_code == 200
        assert collection.doc == before
        payload['evidence_message_ids'] = {'affect': 'invalid'}
        assert client.put('/counseling-sessions/s', json=payload).status_code == 422
    finally:
        app.dependency_overrides.clear()
