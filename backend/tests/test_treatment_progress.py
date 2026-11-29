"""실제 DB에 연결하지 않고 주차 전환의 날짜와 완료 조건을 검증한다."""
import asyncio
from copy import deepcopy
from datetime import datetime, timedelta, timezone
from pathlib import Path
import sys
from unittest.mock import AsyncMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
from routers import treatment_progress as progress

UTC = timezone.utc
START = datetime(2026, 11, 26, 11, tzinfo=UTC)  # 11/26 20:00 KST
BOUNDARY = datetime(2026, 12, 2, 15, tzinfo=UTC)  # 12/3 00:00 KST


class Clock(datetime):
    instant = START

    @classmethod
    def now(cls, tz=None):
        return cls.instant.astimezone(tz or UTC)


def matches(doc, query):
    for key, value in query.items():
        if key == "$or":
            if not any(matches(doc, option) for option in value):
                return False
            continue
        actual = doc.get(key)
        if isinstance(value, dict):
            for operator, expected in value.items():
                if operator == "$exists" and (key in doc) != expected:
                    return False
                if operator == "$ne" and actual == expected:
                    return False
                if operator == "$lte" and (actual is None or actual > expected):
                    return False
        elif actual != value:
            return False
    return True


class Cursor:
    def __init__(self, docs):
        self.docs = deepcopy(docs)

    def sort(self, key, direction=1):
        pairs = key if isinstance(key, list) else [(key, direction)]
        for field, order in reversed(pairs):
            self.docs.sort(key=lambda doc: doc[field], reverse=order < 0)
        return self

    def __aiter__(self):
        async def iterate():
            for doc in self.docs:
                yield deepcopy(doc)
        return iterate()


class Collection:
    def __init__(self, docs=()):
        self.docs = deepcopy(list(docs))

    def find(self, query):
        return Cursor([doc for doc in self.docs if matches(doc, query)])

    async def find_one(self, query, projection=None, sort=None):
        cursor = self.find(query)
        if sort:
            cursor.sort(sort)
        if not cursor.docs:
            return None
        doc = cursor.docs[0]
        return {key: value for key, value in doc.items() if projection.get(key)} if projection else doc

    async def insert_one(self, doc):
        self.docs.append(deepcopy(doc))

    async def update_one(self, query, update, upsert=False):
        await self.find_one_and_update(query, update, upsert=upsert)

    async def find_one_and_update(self, query, update, return_document=None, upsert=False):
        doc = next((doc for doc in self.docs if matches(doc, query)), None)
        if doc is None:
            if not upsert:
                return None
            doc = {key: value for key, value in query.items() if not key.startswith("$")}
            doc.update(deepcopy(update.get("$setOnInsert", {})))
            self.docs.append(doc)
        doc.update(deepcopy(update.get("$set", {})))
        return deepcopy(doc)


def week(number=1, **overrides):
    return dict(
        user_id="test-user", week_number=number, started_at=START,
        ends_at=START + timedelta(days=7), completed_at=None,
        main_completed=True, main_completed_at=START + timedelta(hours=1),
        daily_diary_count=0, daily_relax_count=0, requirements_met=False,
    ) | overrides


def database(*docs):
    return {
        "treatment_progress": Collection(docs),
        "users": Collection([{"user_id": "test-user", "last_completed_week": 0}]),
    }


def active(db, at):
    Clock.instant = at
    with patch.object(progress, "datetime", Clock):
        return asyncio.run(progress._find_effective_progress(
            db=db, collection=db["treatment_progress"], user_id="test-user",
        ))


def test_week_boundary_uses_kst_calendar_date():
    assert progress._week_boundary(START) == BOUNDARY
    assert progress._week_boundary(datetime(2026, 11, 26, 15, tzinfo=UTC)) == datetime(2026, 12, 3, 15, tzinfo=UTC)
    assert progress._week_boundary(datetime(2026, 12, 31, 14, 59, tzinfo=UTC)) == datetime(2027, 1, 6, 15, tzinfo=UTC)
    assert progress._week_boundary(START.replace(tzinfo=None)) == BOUNDARY


def test_week1_needs_main_program_but_no_daily_tasks():
    assert progress._requirements_satisfied(week())
    assert not progress._requirements_satisfied(week(main_completed=False, daily_diary_count=9, daily_relax_count=9))


def test_later_weeks_require_both_daily_task_counts():
    for number in range(2, 9):
        assert not progress._requirements_satisfied(week(number))
        assert not progress._requirements_satisfied(week(number, daily_diary_count=3, daily_relax_count=2))
        assert not progress._requirements_satisfied(week(number, daily_diary_count=2, daily_relax_count=3))
        assert progress._requirements_satisfied(week(number, daily_diary_count=3, daily_relax_count=3))


def test_week1_completion_schedules_week2_without_daily_tasks():
    db = database(week())
    assert active(db, START + timedelta(days=1))["week_number"] == 1
    next_doc = db["treatment_progress"].docs[1]
    assert next_doc["started_at"] == BOUNDARY
    assert next_doc["ends_at"] == BOUNDARY + timedelta(days=7)
    assert db["users"].docs[0]["last_completed_week"] == 1


def test_next_week_opens_at_midnight_and_not_one_second_earlier():
    db = database(week())
    assert active(db, BOUNDARY - timedelta(seconds=1))["week_number"] == 1
    assert active(db, BOUNDARY)["week_number"] == 2
    assert active(db, BOUNDARY + timedelta(seconds=1))["week_number"] == 2
    assert len(db["treatment_progress"].docs) == 2


def test_seven_days_alone_does_not_unlock_next_week():
    db = database(week(main_completed=False))
    assert active(db, BOUNDARY + timedelta(days=3))["week_number"] == 1
    assert len(db["treatment_progress"].docs) == 1


def test_late_completion_opens_next_week_immediately():
    db = database(week(main_completed=False))
    completed = BOUNDARY + timedelta(hours=8)
    db["treatment_progress"].docs[0].update(main_completed=True, main_completed_at=completed)
    assert active(db, completed)["week_number"] == 2
    assert db["treatment_progress"].docs[1]["started_at"] == completed
    assert db["treatment_progress"].docs[1]["ends_at"] == progress._week_boundary(completed)


def test_later_week_waits_for_daily_tasks_even_after_boundary():
    db = database(week(2, daily_diary_count=3, daily_relax_count=2))
    assert active(db, BOUNDARY + timedelta(hours=1))["week_number"] == 2
    db["treatment_progress"].docs[0]["daily_relax_count"] = 3
    assert active(db, BOUNDARY + timedelta(hours=2))["week_number"] == 3
    assert db["treatment_progress"].docs[1]["started_at"] == Clock.instant


def test_existing_pending_week_is_rescheduled_from_old_24_hour_rule():
    completed = START + timedelta(days=1)
    db = database(
        week(completed_at=completed, requirements_met=True),
        week(2, started_at=completed + timedelta(days=1), main_completed=False),
    )
    assert active(db, START + timedelta(days=3))["week_number"] == 1
    assert db["treatment_progress"].docs[1]["started_at"] == BOUNDARY
    assert db["treatment_progress"].docs[0]["completed_at"] == completed


def test_completed_history_and_highest_completed_week_are_preserved():
    db = database(
        week(completed_at=START + timedelta(hours=1)),
        week(2, completed_at=START + timedelta(days=2)),
    )
    db["users"].docs[0]["last_completed_week"] = 2
    active(db, BOUNDARY + timedelta(days=1))
    assert db["users"].docs[0]["last_completed_week"] == 2
    assert db["treatment_progress"].docs[1]["started_at"] == START


def test_week8_does_not_create_week9():
    db = database(week(8, daily_diary_count=3, daily_relax_count=3))
    assert active(db, BOUNDARY)["week_number"] == 8
    assert len(db["treatment_progress"].docs) == 1


def test_repair_does_not_backdate_later_week_daily_completion():
    db = database(week(2))
    completed = BOUNDARY + timedelta(hours=2)
    Clock.instant = completed
    with patch.object(progress, "datetime", Clock), \
        patch.object(progress, "_find_first_completed_edu_session", AsyncMock(return_value={"session_id": "edu", "end_time": START})), \
        patch.object(progress, "_find_first_completed_main_relaxation", AsyncMock(return_value={"_id": "relax", "end_time": START})), \
        patch.object(progress, "_count_completed_daily_diaries_since", AsyncMock(return_value=3)), \
        patch.object(progress, "_count_completed_daily_relaxations_since", AsyncMock(return_value=3)):
        repaired = asyncio.run(progress._repair_treatment_progress_from_logs(db=db, user_id="test-user", week_number=2))
    assert repaired["completed_at"] == completed
    assert db["treatment_progress"].docs[1]["started_at"] == completed
