"""사용자가 실제로 말한 내용을 검색하는 키워드 색인과 원문 발췌."""
import re

STOP_WORDS = {
    '그냥', '너무', '진짜', '정말', '요즘', '오늘', '내일', '어제', '이번', '다음',
    '내가', '제가', '나는', '저는', '걱정', '불안', '무서', '무섭', '두려', '긴장',
    '생각', '어떡', '어떻', '같아', '같은', '것같', '하면', '해서', '하는', '했는',
    '못하', '못할', '있을', '없을', '아닐', '아닌', '정도', '조금', '많이', '계속',
    '때문', '같다', '같고', '이런', '그런', '저런', '예전', '전에', '있던', '있는', '있어',
    '한적', '모두', '나를', '저를', '우리', '항상', '자꾸', '상담', '대화', '기억',
    '말했', '이야', '내용', '무슨', '어떤', '했었', '저번', '지난', '언제', '말한',
    '이전', '그때', '했던', '뭐라', '말씀', '나눈', '다뤘',
}
SUMMARY_FIELDS = ('main_concern', 'core_thought', 'alternative_thought')


def memory_terms(text):
    # 한국어 조사 차이를 흡수한다. 발표가/발표에서 → 발표.
    return sorted({word[:2] for word in re.findall(r'[가-힣]{2,}', text or '')
                   if word[:2] not in STOP_WORDS})


def summary_terms(document):
    return memory_terms(' '.join(document.get(key) or '' for key in SUMMARY_FIELDS))


def transcript_terms(messages):
    return memory_terms(' '.join(m.get('text', '') for m in messages if m.get('role') == 'user'))


def search_pipeline(user_id, terms, exclude_session_id, limit, *, transcript):
    pattern = r'(?<![가-힣])(?:' + '|'.join(re.escape(term) for term in terms) + ')'
    legacy_fields = ([{'messages': {'$elemMatch': {
        'role': 'user', 'text': {'$regex': pattern, '$options': 'i'},
    }}}] if transcript else [
        {field: {'$regex': pattern, '$options': 'i'}} for field in SUMMARY_FIELDS
    ])
    query = {'user_id': user_id, '$or': [
        {'memory_terms': {'$in': terms}},
        {'memory_terms': {'$exists': False}, '$or': legacy_fields},
    ]}
    if exclude_session_id:
        query['session_id'] = {'$ne': exclude_session_id}
    return [
        {'$match': query},
        {'$addFields': {'_memory_score': {'$max': [1, {'$size': {
            '$setIntersection': [{'$ifNull': ['$memory_terms', []]}, terms],
        }}]}}},
        {'$sort': {'_memory_score': -1, 'last_message_at' if transcript else 'ended_at': -1}},
        {'$limit': limit},
    ]


def matching_messages(messages, terms, max_exchanges=3):
    """관련 사용자 발화와 바로 다음 챗봇 응답만 발췌한다."""
    wanted = set(terms)
    ranked = []
    for i, message in enumerate(messages):
        if message.get('role') != 'user':
            continue
        score = len(wanted.intersection(memory_terms(message.get('text', ''))))
        if score:
            ranked.append((score, i))
    ranked.sort(key=lambda pair: (-pair[0], pair[1]))
    indexes = set()
    for _, i in ranked[:max_exchanges]:
        indexes.add(i)
        if i + 1 < len(messages) and messages[i + 1].get('role') == 'assistant':
            indexes.add(i + 1)
    return [messages[i] for i in sorted(indexes)]
