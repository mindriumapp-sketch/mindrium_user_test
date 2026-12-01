from datetime import datetime, timezone
import asyncio
from typing import Any, Dict, List

from core.security import get_current_user_id
from core.utils import parse_datetime_value
from core.counseling_session_storage import compact_session, REMOVED_SESSION_FIELDS, OPTIONAL_SESSION_FIELDS
from core.counseling_memory import memory_terms, summary_terms, transcript_terms, search_pipeline, matching_messages
from db.mongo import get_db
from fastapi import APIRouter, Depends, HTTPException, Query, status
from pymongo import ReturnDocument
from schemas.counseling_transcript import TranscriptBatch, TranscriptMessage, TranscriptResponse, MemorySearchRequest
from pymongo.errors import DuplicateKeyError
from bson import BSON
from schemas.counseling_session import (
    CounselingSessionResponse,
    CounselingSessionUpsert,
)

router = APIRouter(prefix="/counseling-sessions", tags=["counseling_sessions"])

COUNSELING_SESSIONS_COLLECTION = "counseling_sessions"


@router.post('/memory/search')
async def search_counseling_memory(
    payload: MemorySearchRequest,
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    terms = memory_terms(payload.query)[:12]
    if not terms:
        return {'sessions': [], 'transcripts': []}

    async def load(name, transcript):
        cursor = db[name].aggregate(search_pipeline(
            user_id, terms, payload.exclude_session_id, payload.limit, transcript=transcript,
        ), maxTimeMS=2000)
        return [doc async for doc in cursor]

    summaries, transcripts = await asyncio.gather(
        load(COUNSELING_SESSIONS_COLLECTION, False), load('counseling_transcripts', True),
    )
    raw = []
    for doc in transcripts:
        messages = matching_messages(doc.get('messages') or [], terms)
        if not messages:
            continue
        summary = await db[COUNSELING_SESSIONS_COLLECTION].find_one({
            'user_id': user_id, 'session_id': doc['session_id'],
        }, {'completion_status': 1})
        raw.append({
            'session_id': doc['session_id'], 'week': doc['week'],
            'completion_status': (summary or {}).get('completion_status', 'unknown'),
            'last_message_at': doc['last_message_at'],
            'messages': [TranscriptMessage(**m).model_dump() for m in messages],
        })
    return {'sessions': [_serialize(doc) for doc in summaries], 'transcripts': raw}


@router.get('/transcripts')
async def recent_transcripts(
    limit: int = Query(10, ge=1, le=20),
    exclude_session_id: str | None = None,
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    query = {'user_id': user_id, 'message_count': {'$gt': 0}}
    if exclude_session_id:
        query['session_id'] = {'$ne': exclude_session_id}
    cursor = db['counseling_transcripts'].find(query).sort('last_message_at', -1).limit(limit)
    result = []
    async for doc in cursor:
        summary = await db[COUNSELING_SESSIONS_COLLECTION].find_one({
            'user_id': user_id, 'session_id': doc['session_id'],
        }, {'completion_status': 1})
        messages = doc.get('messages') or []
        # 원문 보관은 전체를 유지하고, 기억 조회는 첫 발화와 최근 199개로 제한한다.
        if len(messages) > 200:
            messages = [messages[0], *messages[-199:]]
        result.append({
            'session_id': doc['session_id'], 'week': doc['week'],
            'completion_status': (summary or {}).get('completion_status', 'unknown'),
            'started_at': doc['started_at'], 'last_message_at': doc['last_message_at'],
            'messages': [TranscriptMessage(**m).model_dump() for m in messages],
        })
    return result


@router.put('/{session_id}/transcript')
async def save_transcript(
    session_id: str,
    payload: TranscriptBatch,
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    if payload.user_id != user_id:
        raise HTTPException(status_code=403, detail='로그인 계정이 변경되었습니다.')
    now = datetime.now(timezone.utc)
    messages = [m.model_dump() for m in payload.messages]
    # MongoDB 단일 문서 크기 제한 안에서 저장한다.
    if len(BSON.encode({'messages': messages})) > 15 * 1024 * 1024:
        raise HTTPException(status_code=413, detail='대화 기록이 너무 큽니다.')
    collection = db['counseling_transcripts']
    identity = {'user_id': user_id, 'session_id': session_id}
    try:
        await collection.update_one(identity, {'$setOnInsert': {
            **identity, 'week': payload.week, 'messages': messages, 'message_count': len(messages),
            'turn_count': sum(m['role'] == 'user' for m in messages),
            'started_at': messages[0]['created_at'],
            'last_message_at': messages[-1]['created_at'],
            'created_at': now, 'updated_at': now, 'memory_terms': transcript_terms(messages),
        }}, upsert=True)
    except DuplicateKeyError:
        pass  # 같은 세션의 동시 첫 저장은 아래에서 다시 읽는다.

    def comparable(message):
        # MongoDB가 반환하는 UTC naive 시간과 요청의 aware 시간을 통일한다.
        result = dict(message)
        stamp = parse_datetime_value(result['created_at'])
        result['created_at'] = stamp.astimezone(timezone.utc).isoformat(timespec='milliseconds')
        return result

    for _ in range(10):
        existing = await collection.find_one(identity)
        old = existing['messages']
        shared = min(len(old), len(messages))
        if any(comparable(old[i]) != comparable(messages[i]) for i in range(shared)):
            raise HTTPException(status_code=409, detail='이미 저장된 대화와 내용이 다릅니다.')
        if len(old) >= len(messages):
            return {'session_id': session_id, 'message_count': len(old)}
        # 읽은 이후 더 긴 대화가 저장됐다면 다시 읽는다. 과거 스냅샷은 덮어쓰지 않는다.
        updated = await collection.find_one_and_update(
            {**identity, 'message_count': len(old)},
            {'$set': {
                'messages': messages, 'message_count': len(messages),
                'turn_count': sum(m['role'] == 'user' for m in messages),
                'last_message_at': messages[-1]['created_at'], 'updated_at': now,
                'memory_terms': transcript_terms(messages),
            }}, return_document=ReturnDocument.AFTER,
        )
        if updated is not None:
            return {'session_id': session_id, 'message_count': len(messages)}
    raise HTTPException(status_code=409, detail='다른 저장 요청을 처리 중입니다. 다시 시도해 주세요.')


@router.get('/{session_id}/transcript', response_model=TranscriptResponse)
async def get_transcript(
    session_id: str,
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    doc = await db['counseling_transcripts'].find_one({
        'user_id': user_id, 'session_id': session_id,
    })
    if doc is None:
        raise HTTPException(status_code=404, detail='대화 기록이 없습니다.')
    return TranscriptResponse(**doc)


def _serialize(doc: Dict[str, Any]) -> Dict[str, Any]:
    return compact_session({
        'session_id': doc.get('session_id'), 'user_id': doc.get('user_id'),
        'week': doc.get('week', 0), 'completion_status': doc.get('completion_status'),
        'main_concern': doc.get('main_concern'), 'core_thought': doc.get('core_thought'),
        'alternative_thought': doc.get('alternative_thought'),
        'intervention_used': doc.get('intervention_used'),
        'intervention_outcome': doc.get('intervention_outcome'),
        'provenance_ids': list(doc.get('provenance_ids') or []),
        'evidence_message_ids': dict(doc.get('evidence_message_ids') or {}),
        'ended_at': parse_datetime_value(doc.get('ended_at')),
        'created_at': parse_datetime_value(doc.get('created_at')),
        'updated_at': parse_datetime_value(doc.get('updated_at')),
    })


@router.put(
    "/{session_id}",
    response_model=CounselingSessionResponse,
    response_model_exclude_none=True,
    summary="상담 세션 요약 upsert",
)
async def upsert_counseling_session(
    session_id: str,
    payload: CounselingSessionUpsert,
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    if payload.session_id != session_id:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="session_id가 경로와 본문에서 다릅니다.",
        )

    collection = db[COUNSELING_SESSIONS_COLLECTION]
    now = datetime.now(timezone.utc)

    existing = await collection.find_one(
        {"user_id": user_id, "session_id": session_id}
    )

    # 정상 종료된 세션은 화면 이탈 스냅샷으로 덮어쓰지 않는다.
    # 두 저장 경로가 같은 세션을 두고 경쟁하기 때문이다.
    if (
        existing is not None
        and existing.get("completion_status") == "completed"
        and payload.completion_status != "completed"
    ):
        return CounselingSessionResponse(**_serialize(existing))

    document = compact_session(payload.model_dump())
    document.pop("session_id", None)
    document["updated_at"] = now
    document["memory_terms"] = summary_terms(document)

    updated = await collection.find_one_and_update(
        {"user_id": user_id, "session_id": session_id},
        {
            "$set": document,
            "$unset": {field: '' for field in (*REMOVED_SESSION_FIELDS, *OPTIONAL_SESSION_FIELDS) if field not in document},
            "$setOnInsert": {
                "user_id": user_id,
                "session_id": session_id,
                "created_at": now,
            },
        },
        upsert=True,
        return_document=ReturnDocument.AFTER,
    )

    return CounselingSessionResponse(**_serialize(updated))


@router.get(
    "",
    response_model=List[CounselingSessionResponse],
    response_model_exclude_none=True,
    summary="최근 상담 세션 조회",
)
async def list_counseling_sessions(
    limit: int = Query(5, ge=1, le=20),
    completion_status: str | None = Query(
        None,
        description="completed 만 받으려면 지정한다. 다음 세션 개인화는 completed 를 우선한다.",
    ),
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    query: Dict[str, Any] = {"user_id": user_id}
    if completion_status is not None:
        query["completion_status"] = completion_status

    cursor = (
        db[COUNSELING_SESSIONS_COLLECTION]
        .find(query)
        .sort("ended_at", -1)
        .limit(limit)
    )

    return [CounselingSessionResponse(**_serialize(doc)) async for doc in cursor]
