from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional
import uuid

from fastapi import APIRouter, Depends, HTTPException, Path, Query
from core.today_task_draft_progress import (
    TODAY_TASK_ROUTE,
    completed_draft_progress_filter,
)
from core.utils import ensure_utc, kst_midnight, parse_datetime_value
from core.security import get_current_user_id
from db.mongo import get_db
from pymongo import ReturnDocument
from schemas.treatment_progress import TreatmentProgressResponse

router = APIRouter(prefix="/treatment-progress", tags=["treatment_progress"])

TREATMENT_PROGRESS_COLLECTION = "treatment_progress"


def _week_boundary(started_at: datetime) -> datetime:
    """주차 시작일에서 7일 뒤 KST 자정을 UTC로 반환한다."""
    return (kst_midnight(started_at) + timedelta(days=7)).astimezone(timezone.utc)


def _requirements_satisfied(progress: Dict[str, Any]) -> bool:
    if not progress.get("main_completed", False):
        return False
    return int(progress["week_number"]) == 1 or (
        int(progress.get("daily_relax_count") or 0) >= 3
        and int(progress.get("daily_diary_count") or 0) >= 3
    )


def _serialize_progress(doc: Dict[str, Any]) -> Dict[str, Any]:
    return {
        "progress_id": doc.get("progress_id"),
        "user_id": doc.get("user_id"),
        "week_number": doc.get("week_number"),
        "started_at": parse_datetime_value(doc.get("started_at")),
        "ends_at": _week_boundary(parse_datetime_value(doc["started_at"])),
        "edu_session_id": doc.get("edu_session_id"),
        "relaxation_task_id": doc.get("relaxation_task_id"),
        "main_completed": bool(doc.get("main_completed", False)),
        "main_completed_at": parse_datetime_value(doc.get("main_completed_at")),
        "daily_relax_count": int(doc.get("daily_relax_count") or 0),
        "daily_diary_count": int(doc.get("daily_diary_count") or 0),
        "requirements_met": bool(doc.get("requirements_met", False)),
        "completed_at": parse_datetime_value(doc.get("completed_at")),
        "created_at": parse_datetime_value(doc.get("created_at")),
        "updated_at": parse_datetime_value(doc.get("updated_at")),
    }


async def ensure_week1_progress(
    db,
    user_id: str,
) -> None:
    collection = db[TREATMENT_PROGRESS_COLLECTION]
    existing = await collection.find_one({"user_id": user_id})

    if existing is not None:
        return

    now_utc = datetime.now(timezone.utc)
    await collection.insert_one(
        {
            "progress_id": f"tp_{uuid.uuid4().hex[:8]}",
            "user_id": user_id,
            "week_number": 1,
            "started_at": now_utc,
            "ends_at": _week_boundary(now_utc),
            "edu_session_id": None,
            "relaxation_task_id": None,
            "main_completed": False,
            "main_completed_at": None,
            "daily_relax_count": 0,
            "daily_diary_count": 0,
            "requirements_met": False,
            "completed_at": None,
            "created_at": now_utc,
            "updated_at": now_utc,
        }
    )


async def _find_active_progress(
    *,
    collection,
    user_id: str,
    week_number: int | None = None,
    projection: Dict[str, Any] | None = None,
) -> Dict[str, Any] | None:
    now_utc = datetime.now(timezone.utc)
    query: Dict[str, Any] = {
        "user_id": user_id,
        "completed_at": None,
        "started_at": {"$lte": now_utc},
    }
    if week_number is not None:
        query["week_number"] = week_number

    return await collection.find_one(
        query,
        projection,
        sort=[("week_number", -1)],
    )


async def _find_latest_completed_progress(
    *,
    collection,
    user_id: str,
    week_number: int | None = None,
    projection: Dict[str, Any] | None = None,
) -> Dict[str, Any] | None:
    query: Dict[str, Any] = {
        "user_id": user_id,
        "completed_at": {"$ne": None},
    }
    if week_number is not None:
        query["week_number"] = week_number

    return await collection.find_one(
        query,
        projection,
        sort=[("week_number", -1)],
    )


async def _find_effective_progress(
    *,
    db,
    collection,
    user_id: str,
    week_number: int | None = None,
    projection: Dict[str, Any] | None = None,
) -> Dict[str, Any] | None:
    await _reconcile_progress(db=db, collection=collection, user_id=user_id)
    progress = await _find_active_progress(
        collection=collection,
        user_id=user_id,
        week_number=week_number,
        projection=projection,
    )
    if progress is not None:
        return progress

    return await _find_latest_completed_progress(
        collection=collection,
        user_id=user_id,
        week_number=week_number,
        projection=projection,
    )


async def _refresh_requirements_met(
    *,
    db,
    collection,
    progress_doc: Dict[str, Any],
    synced_at: datetime,
) -> Dict[str, Any]:
    completed_at = parse_datetime_value(progress_doc.get("completed_at"))
    if completed_at is None and not _requirements_satisfied(progress_doc):
        return progress_doc

    started_at = parse_datetime_value(progress_doc.get("started_at"))
    if started_at is None:
        return progress_doc
    now_utc = datetime.now(timezone.utc)
    if started_at > now_utc:
        return progress_doc
    completed_at = completed_at or ensure_utc(synced_at) or now_utc
    boundary = _week_boundary(started_at)
    updated_doc = await collection.find_one_and_update(
        {
            "user_id": progress_doc["user_id"],
            "week_number": int(progress_doc["week_number"]),
        },
        {
            "$set": {
                "requirements_met": True,
                "completed_at": completed_at,
                "ends_at": boundary,
                "updated_at": now_utc,
            }
        },
        return_document=ReturnDocument.AFTER,
    )
    if updated_doc is None:
        return progress_doc

    current_week = int(updated_doc["week_number"])
    # 이전 주차를 다시 조회해도 사용자 전체 완료 주차가 뒤로 가지 않는다.
    await db["users"].update_one(
        {
            "user_id": updated_doc["user_id"],
            "$or": [
                {"last_completed_week": {"$exists": False}},
                {"last_completed_week": {"$lte": current_week}},
            ],
        },
        {"$set": {
            "last_completed_week": current_week,
            "last_completed_at": completed_at,
            "updated_at": now_utc,
        }},
    )
    if current_week < 8:
        next_week = current_week + 1
        next_start = max(boundary, completed_at)
        # 먼저 끝내면 7일 뒤 자정, 늦게 끝내면 완료 즉시 다음 주차를 시작한다.
        await collection.update_one(
            {"user_id": updated_doc["user_id"], "week_number": next_week},
            {"$setOnInsert": {
                "progress_id": f"tp_{uuid.uuid4().hex[:8]}",
                "user_id": updated_doc["user_id"],
                "week_number": next_week,
                "started_at": next_start,
                "ends_at": _week_boundary(next_start),
                "edu_session_id": None,
                "relaxation_task_id": None,
                "main_completed": False,
                "main_completed_at": None,
                "daily_relax_count": 0,
                "daily_diary_count": 0,
                "requirements_met": False,
                "completed_at": None,
                "created_at": now_utc,
                "updated_at": now_utc,
            }},
            upsert=True,
        )
        # 기존의 완료 후 24시간 대기로 예약된 미완료 주차도 새 기준에 맞춘다.
        await collection.update_one(
            {
                "user_id": updated_doc["user_id"],
                "week_number": next_week,
                "completed_at": None,
                "started_at": {"$ne": next_start},
            },
            {"$set": {
                "started_at": next_start,
                "ends_at": _week_boundary(next_start),
                "updated_at": now_utc,
            }},
        )
    return updated_doc


async def _reconcile_progress(*, db, collection, user_id: str) -> None:
    """기존 계정에도 1주차 과제 면제와 KST 주차 경계를 적용한다.

    완료한 기록은 보존하고 미완료 주차의 시작 시각만 새 규칙에 맞춘다.
    """
    cursor = collection.find({"user_id": user_id}).sort("week_number", 1)
    weeks = [int(doc["week_number"]) async for doc in cursor]
    for week in weeks:
        # 앞 주차를 처리하면서 시작 시각이 바뀔 수 있으므로 다시 읽는다.
        progress = await collection.find_one({"user_id": user_id, "week_number": week})
        started_at = parse_datetime_value(progress.get("started_at"))
        now_utc = datetime.now(timezone.utc)
        if started_at is None or started_at > now_utc:
            continue
        completed_at = parse_datetime_value(progress.get("completed_at"))
        if completed_at is None and not _requirements_satisfied(progress):
            continue
        synced_at = now_utc
        if week == 1:
            synced_at = parse_datetime_value(progress.get("main_completed_at")) or now_utc
        await _refresh_requirements_met(
            db=db,
            collection=collection,
            progress_doc=progress,
            synced_at=synced_at,
        )


async def _find_first_completed_edu_session(
    *,
    db,
    user_id: str,
    week_number: int,
) -> Dict[str, Any] | None:
    cursor = db["edu_sessions"].find(
        {
            "user_id": user_id,
            "week_number": week_number,
            "completed": True,
            "end_time": {"$ne": None},
        }
    ).sort([("end_time", 1), ("start_time", 1)])

    async for doc in cursor:
        total_stages = doc.get("total_stages")
        last_stage_idx = doc.get("last_stage_idx")
        if (
            isinstance(total_stages, int)
            and isinstance(last_stage_idx, int)
            and last_stage_idx >= total_stages
        ):
            return doc
    return None


async def _find_first_completed_main_relaxation(
    *,
    db,
    user_id: str,
    week_number: int,
) -> Dict[str, Any] | None:
    return await db["relaxation_tasks"].find_one(
        {
            "user_id": user_id,
            "week_number": week_number,
            "task_id": f"week{week_number}_education",
            "end_time": {"$ne": None},
            "duration_seconds": {"$gt": 0},
        },
        sort=[("end_time", 1), ("start_time", 1)],
    )


async def _count_completed_daily_diaries_since(
    *,
    db,
    user_id: str,
    started_at: datetime,
) -> int:
    return await db["diaries"].count_documents(
        {
            "user_id": user_id,
            "route": TODAY_TASK_ROUTE,
            "draft_progress": completed_draft_progress_filter(),
            "created_at": {"$gte": started_at},
        }
    )


async def _count_completed_daily_relaxations_since(
    *,
    db,
    user_id: str,
    week_number: int,
    started_at: datetime,
) -> int:
    return await db["relaxation_tasks"].count_documents(
        {
            "user_id": user_id,
            "week_number": week_number,
            "task_id": "daily_review",
            "end_time": {"$ne": None},
            "duration_seconds": {"$gt": 0},
            "start_time": {"$gte": started_at},
        }
    )


async def _repair_treatment_progress_from_logs(
    *,
    db,
    user_id: str,
    week_number: int,
) -> Dict[str, Any] | None:
    collection = db[TREATMENT_PROGRESS_COLLECTION]
    progress = await collection.find_one({"user_id": user_id, "week_number": week_number})
    if progress is None:
        return None

    started_at = parse_datetime_value(progress.get("started_at"))
    if started_at is None:
        started_at = datetime.now(timezone.utc)

    edu_doc = await _find_first_completed_edu_session(
        db=db,
        user_id=user_id,
        week_number=week_number,
    )
    relax_doc = await _find_first_completed_main_relaxation(
        db=db,
        user_id=user_id,
        week_number=week_number,
    )
    daily_diary_count = await _count_completed_daily_diaries_since(
        db=db,
        user_id=user_id,
        started_at=started_at,
    )
    daily_relax_count = await _count_completed_daily_relaxations_since(
        db=db,
        user_id=user_id,
        week_number=week_number,
        started_at=started_at,
    )

    edu_session_id = edu_doc.get("session_id") if edu_doc else None
    relax_task_id = str(relax_doc["_id"]) if relax_doc else None
    edu_completed_at = parse_datetime_value(edu_doc.get("end_time")) if edu_doc else None
    relax_completed_at = parse_datetime_value(relax_doc.get("end_time")) if relax_doc else None
    completed_times = [dt for dt in [edu_completed_at, relax_completed_at] if dt is not None]
    main_completed_at = max(completed_times) if len(completed_times) == 2 else None
    main_completed = edu_session_id is not None and relax_task_id is not None
    requirements_met = _requirements_satisfied({
        "week_number": week_number,
        "main_completed": main_completed,
        "daily_diary_count": daily_diary_count,
        "daily_relax_count": daily_relax_count,
    })
    existing_completed_at = parse_datetime_value(progress.get("completed_at"))

    update_doc: Dict[str, Any] = {
        "edu_session_id": edu_session_id,
        "relaxation_task_id": relax_task_id,
        "main_completed": main_completed,
        "main_completed_at": main_completed_at,
        "daily_diary_count": daily_diary_count,
        "daily_relax_count": daily_relax_count,
        "requirements_met": requirements_met or existing_completed_at is not None,
        "updated_at": datetime.now(timezone.utc),
    }
    if requirements_met and existing_completed_at is not None:
        update_doc["completed_at"] = existing_completed_at

    progress = await collection.find_one_and_update(
        {"user_id": user_id, "week_number": week_number},
        {"$set": update_doc},
        return_document=ReturnDocument.AFTER,
    )
    if progress is None:
        return None

    if requirements_met and existing_completed_at is None:
        # 2주차부터는 과제를 끝낸 시각보다 앞선 교육 완료일로 소급하지 않는다.
        synced_at = (
            main_completed_at if week_number == 1 and main_completed_at is not None
            else datetime.now(timezone.utc)
        )
        progress = await _refresh_requirements_met(
            db=db,
            collection=collection,
            progress_doc=progress,
            synced_at=synced_at,
        )
    return progress


@router.get(
    "",
    response_model=List[TreatmentProgressResponse],
    summary="치료 진행 상태 목록 조회",
)
async def list_treatment_progress(
    week_number: Optional[int] = Query(default=None, ge=1, le=8),
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    collection = db[TREATMENT_PROGRESS_COLLECTION]
    await _reconcile_progress(db=db, collection=collection, user_id=user_id)

    query: Dict[str, Any] = {"user_id": user_id}
    if week_number is not None:
        query["week_number"] = week_number

    cursor = collection.find(query).sort([("week_number", 1), ("started_at", 1)])

    docs: List[TreatmentProgressResponse] = []
    async for doc in cursor:
        docs.append(TreatmentProgressResponse(**_serialize_progress(doc)))
    return docs


@router.get(
    "/active",
    response_model=TreatmentProgressResponse,
    summary="현재 진행 중인 치료 진행 상태 조회",
)
async def get_active_treatment_progress(
    week_number: Optional[int] = Query(default=None, ge=1, le=8),
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    collection = db[TREATMENT_PROGRESS_COLLECTION]
    progress = await _find_effective_progress(
        db=db,
        collection=collection,
        user_id=user_id,
        week_number=week_number,
    )
    if not progress:
        raise HTTPException(status_code=404, detail="Active treatment progress not found")

    return TreatmentProgressResponse(**_serialize_progress(progress))


@router.post(
    "/{week_number}/repair",
    response_model=TreatmentProgressResponse,
    summary="현재 사용자 특정 주차 치료 진행 상태 재동기화",
)
async def repair_treatment_progress(
    week_number: int = Path(..., ge=1, le=8),
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    progress = await _repair_treatment_progress_from_logs(
        db=db,
        user_id=user_id,
        week_number=week_number,
    )
    if not progress:
        raise HTTPException(status_code=404, detail="Treatment progress not found")

    return TreatmentProgressResponse(**_serialize_progress(progress))


@router.get(
    "/{week_number}",
    response_model=TreatmentProgressResponse,
    summary="특정 주차 치료 진행 상태 조회",
)
async def get_treatment_progress(
    week_number: int = Path(..., ge=1, le=8),
    user_id: str = Depends(get_current_user_id),
    db=Depends(get_db),
):
    collection = db[TREATMENT_PROGRESS_COLLECTION]
    await _reconcile_progress(db=db, collection=collection, user_id=user_id)
    progress = await collection.find_one(
        {"user_id": user_id, "week_number": week_number},
        sort=[("started_at", -1)],
    )
    if not progress:
        raise HTTPException(status_code=404, detail="Treatment progress not found")

    return TreatmentProgressResponse(**_serialize_progress(progress))
