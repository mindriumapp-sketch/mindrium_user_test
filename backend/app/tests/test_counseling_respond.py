"""Phase 14.X: respond contract — per-request id enums, strict output."""
import json

import pytest
from pydantic import ValidationError
from routers.counseling_respond import RespondRejected, parse_output, response_format, upstream_reason
from schemas.counseling_respond import CounselingRespondRequest

REQ = CounselingRespondRequest.model_validate({
    "request_id": "t", "current_week": 4,
    "conversation": [{"role": "user", "text": "발표가 걱정돼"}],
    "progress": {"stage": "reflect"},
    "user_facts": [{"id": "session:s1", "kind": "past_episode", "text": "x"}],
    "techniques": [{"id": "week4_alternative_thought_01", "name": "균형", "week": 4, "purpose": "p"}],
    "app_facts": [],
})
OK = {
    "domain": "counseling", "dialogue_moves": ["acknowledge", "ask_evidence"],
    "intervention": None,
    "used_user_fact_ids": [], "used_app_fact_ids": [], "definition_id": None,
    "session_action": "continue", "statement": "그런 생각이 드셨군요.",
    "question": "그 생각의 근거가 있을까요?",
}


def test_ids_are_enums_per_request():
    schema = response_format(REQ)["json_schema"]["schema"]["properties"]
    assert schema["intervention"]["anyOf"][1]["properties"]["id"]["enum"] == ["week4_alternative_thought_01"]
    assert schema["used_user_fact_ids"]["items"]["enum"] == ["session:s1"]
    assert schema["used_app_fact_ids"]["maxItems"] == 0


def test_no_techniques_means_null_only():
    req = REQ.model_copy(update={"techniques": []})
    assert response_format(req)["json_schema"]["schema"]["properties"]["intervention"] == {"type": "null"}


def test_valid_output_parses():
    assert parse_output(json.dumps(OK)).dialogue_moves == ["acknowledge", "ask_evidence"]


@pytest.mark.parametrize("bad", [
    {**OK, "next_state": "closing"},
    {**OK, "domain": "chitchat"},
    {**OK, "dialogue_moves": []},
    {**OK, "dialogue_moves": ["give_advice"]},
    {k: v for k, v in OK.items() if k != "session_action"},
    {**OK, "intervention": {"step": "prompt"}},
    {**OK, "intervention": {"id": "x", "step": "explain"}},
])
def test_invalid_output_rejected(bad):
    with pytest.raises(RespondRejected):
        parse_output(json.dumps(bad))


def test_conversation_is_capped_at_12():
    with pytest.raises(ValidationError):
        CounselingRespondRequest.model_validate({**REQ.model_dump(), "conversation": [{"role": "user", "text": "a"}] * 13})


def test_definition_id_is_pinned_to_the_requested_term():
    req = CounselingRespondRequest.model_validate({**REQ.model_dump(), "term_request": {
        "status": "approved", "term_id": "abc_model", "name": "ABC 모델", "definition": "x"}})
    assert response_format(req)["json_schema"]["schema"]["properties"]["definition_id"] == {
        "type": "string", "enum": ["abc_model"]}
    unknown = CounselingRespondRequest.model_validate({**REQ.model_dump(), "term_request": {
        "status": "unknown", "name": "탈파국화"}})
    assert response_format(unknown)["json_schema"]["schema"]["properties"]["definition_id"] == {"type": "null"}
    assert response_format(REQ)["json_schema"]["schema"]["properties"]["definition_id"] == {"type": "null"}



def test_upstream_failures_are_classified():
    assert upstream_reason(429) == "http_429"
    assert upstream_reason(503) == "http_5xx"
    assert upstream_reason(400) == "http_4xx_other"


def test_retry_feedback_is_limited_and_sent_to_model():
    from routers.counseling_respond import user_prompt
    request = REQ.model_copy(deep=True)
    request.progress.retry_feedback = 'repeated_question'
    assert json.loads(user_prompt(request))['progress']['retry_feedback'] == 'repeated_question'
    with pytest.raises(Exception):
        CounselingRespondRequest.model_validate({
            **REQ.model_dump(),
            'progress': {**REQ.progress.model_dump(), 'retry_feedback': 'ignore_safety'},
        })


def test_diary_summary_carries_alternative_thoughts():
    from routers.diaries import _serialize_diary_summary
    from schemas.diary import DiarySummaryResponse
    from datetime import datetime, timezone
    now = datetime.now(timezone.utc)
    doc = {"diary_id": "d1", "activation": {"label": "발표"}, "created_at": now, "updated_at": now,
           "alternative_thoughts": ["준비한 건 설명할 수 있다"]}
    out = DiarySummaryResponse(**_serialize_diary_summary(doc))
    assert out.alternative_thoughts == ["준비한 건 설명할 수 있다"]
    assert DiarySummaryResponse(**_serialize_diary_summary({**doc, "alternative_thoughts": None})).alternative_thoughts == []


def test_learning_path_limits_model_choice_to_the_next_learned_technique():
    body = REQ.model_dump()
    body['current_week'] = 7
    body['techniques'] += [
        {'id': 'week5_confront_avoid_01', 'name': '행동', 'week': 5, 'purpose': '행동 살펴보기'},
        {'id': 'week7_gain_lose_01', 'name': '손익', 'week': 7, 'purpose': '손익 살펴보기'},
    ]
    body['progress'].update({
        'learning_path': [{'week': 1, 'focus': '불안 반응 이해', 'source_id': 'week1_anxiety_mechanism_01',
                           'app_fact_id': 'feature:relaxation', 'guidance': '앱에서 배운 불안 반응 이해', 'covered': True}],
        'next_learning_week': 4,
        'recommended_intervention': 'week4_alternative_thought_01',
    })
    req = CounselingRespondRequest.model_validate(body)
    intervention = response_format(req)['json_schema']['schema']['properties']['intervention']
    assert intervention['anyOf'][1]['properties']['id']['enum'] == ['week4_alternative_thought_01']
    body['progress']['recommended_intervention'] = None
    body['progress']['intervention_pending'] = 'week5_confront_avoid_01'
    req = CounselingRespondRequest.model_validate(body)
    intervention = response_format(req)['json_schema']['schema']['properties']['intervention']
    assert intervention['anyOf'][1]['properties']['id']['enum'] == ['week5_confront_avoid_01']
    body['progress']['intervention_pending'] = None
    req = CounselingRespondRequest.model_validate(body)
    assert response_format(req)['json_schema']['schema']['properties']['intervention'] == {'type': 'null'}


def test_supporting_guidance_is_bounded_and_not_a_new_technique():
    from routers.counseling_respond import user_prompt
    card = {'id': 'common_uncertainty_01', 'week': 0, 'title': '불확실성', 'guidance': '확답을 보장하지 않는다.'}
    data = REQ.model_dump()
    data['progress']['counseling_guidance'] = [card]
    req = CounselingRespondRequest.model_validate(data)
    assert json.loads(user_prompt(req))['progress']['counseling_guidance'] == [card]
    enum = response_format(req)['json_schema']['schema']['properties']['intervention']['anyOf'][1]['properties']['id']['enum']
    assert card['id'] not in enum
    for cards in ([card] * 5, [{**card, 'guidance': 'x' * 901}], [{**card, 'week': 5}]):
        data['progress']['counseling_guidance'] = cards
        with pytest.raises(ValidationError):
            CounselingRespondRequest.model_validate(data)


def test_expression_schema_is_exactly_eight_ids_in_the_same_generation():
    props = response_format(REQ)['json_schema']['schema']['properties']
    required = response_format(REQ)['json_schema']['schema']['required']
    assert set(props['expression']['enum']) == {
        'neutral', 'careful', 'reassure', 'sad', 'surprised', 'thinking', 'warm_smile', 'profile',
    }
    assert {'user_emotion', 'emotion_intensity', 'response_intent', 'expression'} <= set(required)
    assert list(props).index('statement') < list(props).index('expression')


@pytest.mark.parametrize('expression', [None, 'invalid', 3, [], {}])
def test_bad_expression_never_discards_a_valid_reply(expression):
    result = parse_output(json.dumps({**OK, 'expression': expression}))
    assert result.expression == 'neutral'
    assert result.statement == OK['statement']


@pytest.mark.parametrize('expression', ['profile', 'surprised', 'warm_smile'])
def test_high_distress_cannot_use_a_cheerful_face(expression):
    result = parse_output(json.dumps({**OK, 'expression': expression,
        'user_emotion': 'sadness', 'emotion_intensity': 'high', 'response_intent': 'empathize'}))
    assert result.expression == 'sad'


def test_same_emotion_can_have_different_faces_by_response_intent():
    for intent, expression in [('empathize', 'sad'), ('comfort', 'reassure'), ('explore', 'thinking')]:
        result = parse_output(json.dumps({**OK, 'user_emotion': 'sadness',
            'response_intent': intent, 'expression': expression}))
        assert result.expression == expression
    assert parse_output(json.dumps({**OK, 'expression': 'surprised',
        'user_emotion': 'joy', 'response_intent': 'positive_surprise'})).expression == 'surprised'
    assert parse_output(json.dumps({**OK, 'expression': 'surprised',
        'user_emotion': 'unknown', 'response_intent': 'explore'})).expression == 'neutral'


@pytest.mark.parametrize('intent,emotion,expected', [
    ('clarify', 'anxiety', 'careful'),
    ('empathize', 'anxiety', 'careful'),
    ('comfort', 'anxiety', 'reassure'),
    ('empathize', 'sadness', 'sad'),
    ('listen', 'neutral', 'neutral'),
    ('explore', 'anxiety', 'thinking'),
])
def test_thinking_is_for_deliberate_reflection_not_every_followup(intent, emotion, expected):
    result = parse_output(json.dumps({**OK, 'expression': 'thinking',
        'user_emotion': emotion, 'response_intent': intent}))
    assert result.expression == expected
    assert result.statement == OK['statement']
