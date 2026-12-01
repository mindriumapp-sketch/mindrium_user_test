"""상담 요약 저장 정책. 전송 호환성과 실제 보관 필드를 분리한다."""
REMOVED_SESSION_FIELDS = (
    'final_state', 'safety_level', 'core_thought_source', 'affect',
    'sud_start', 'sud_end', 'activity_recommended', 'unfinished_issue',
    'turn_count', 'started_at',
)
OPTIONAL_SESSION_FIELDS = (
    'main_concern', 'core_thought', 'alternative_thought', 'intervention_used',
    'intervention_outcome', 'provenance_ids', 'evidence_message_ids',
)


def normalized_text(value):
    return ''.join(char for char in (value or '') if char.isalnum()).casefold()


def compact_session(document):
    result = {key: value for key, value in document.items()
              if key not in REMOVED_SESSION_FIELDS and value is not None}
    for key in OPTIONAL_SESSION_FIELDS:
        value = result.get(key)
        if isinstance(value, str):
            value = value.strip()
            if value:
                result[key] = value
        if value in (None, '', [], {}):
            result.pop(key, None)
    concern, core = result.get('main_concern'), result.get('core_thought')
    if concern and core and normalized_text(concern) == normalized_text(core):
        result.pop('main_concern', None)
    evidence = dict(result.get('evidence_message_ids') or {})
    for field in ('main_concern', 'core_thought', 'alternative_thought', 'intervention_used', 'intervention_outcome'):
        if field not in result:
            evidence.pop(field, None)
    if 'alternative_thought' not in result:
        evidence.pop('alternative_thought_review', None)
    if evidence:
        result['evidence_message_ids'] = evidence
    else:
        result.pop('evidence_message_ids', None)
    return result
