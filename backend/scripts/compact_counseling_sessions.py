#!/usr/bin/env python3
"""요약 필드를 정리한다. 기본은 점검이며 --apply일 때 백업 후 반영한다."""
import argparse
from collections import Counter
from datetime import datetime, timezone
import gzip
import os
from pathlib import Path
import sys
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'app'))
from bson import BSON
from dotenv import dotenv_values
from pymongo import MongoClient
from core.counseling_session_storage import compact_session, OPTIONAL_SESSION_FIELDS, REMOVED_SESSION_FIELDS
from core.counseling_memory import summary_terms


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--env-file', default=str(Path(__file__).resolve().parents[1] / 'app' / '.env'))
    parser.add_argument('--database', required=True)
    parser.add_argument('--backup-dir', default='/tmp')
    parser.add_argument('--apply', action='store_true')
    args = parser.parse_args()
    values = dotenv_values(args.env_file)
    if values.get('DB_NAME') != args.database:
        raise SystemExit('선택한 DB와 환경 변수의 DB_NAME이 다릅니다.')
    client = MongoClient(values['MONGO_URI'], serverSelectionTimeoutMS=7000)
    try:
        db = client[args.database]
        collection = db['counseling_sessions']
        docs = list(collection.find({}))
        planned = []
        removed = Counter()
        for doc in docs:
            compacted = compact_session(doc)
            evidence = dict(compacted.get('evidence_message_ids') or {})
            transcript = db['counseling_transcripts'].find_one(
                {'user_id': doc['user_id'], 'session_id': doc['session_id']}, {'messages': 1},
            )
            for field in ('main_concern', 'core_thought', 'alternative_thought'):
                text = compacted.get(field)
                if not text or field in evidence:
                    continue
                for message in (transcript or {}).get('messages', []):
                    if message.get('role') == 'user' and text in message.get('text', ''):
                        evidence[field] = message['message_id']
                        break
            if evidence:
                compacted['evidence_message_ids'] = evidence
            compacted['memory_terms'] = summary_terms(compacted)
            fields = set(doc).difference(compacted)
            removed.update(fields)
            if compacted != doc:
                planned.append((doc, compacted, fields))
        print('DB:', args.database, '전체 문서:', len(docs), '정리 대상:', len(planned))
        print('제거 필드별 문서 수:', dict(sorted(removed.items())))
        if not args.apply or not planned:
            print('점검만 완료했습니다.' if not args.apply else '변경할 내용이 없습니다.')
            return
        directory = Path(args.backup_dir)
        directory.mkdir(parents=True, exist_ok=True)
        stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
        backup = directory / f'{args.database}-counseling-sessions-before-compact-{stamp}-{uuid.uuid4().hex[:8]}.bson.gz'
        with backup.open('xb') as raw:
            os.chmod(backup, 0o600)
            with gzip.GzipFile(fileobj=raw, mode='wb') as zipped:
                for doc in docs:
                    zipped.write(BSON.encode(doc))
        print('백업:', backup)
        changed = skipped = 0
        for doc, compacted, fields in planned:
            identity = {'_id': doc['_id'], 'user_id': doc['user_id']}
            # 정리 도중 앱이 갱신한 문서는 덮어쓰지 않는다.
            identity['updated_at'] = doc.get('updated_at')
            set_fields = {k: v for k, v in compacted.items() if k != '_id' and doc.get(k) != v}
            update = {}
            if set_fields:
                update['$set'] = set_fields
            if fields:
                update['$unset'] = {k: '' for k in fields}
            result = collection.update_one(identity, update)
            changed += result.modified_count
            skipped += int(result.matched_count == 0)
        print('정리 완료:', changed, '동시 갱신으로 건너뜀:', skipped)
        assert collection.count_documents({'_id': {'$in': [doc['_id'] for doc in docs]}}) == len(docs), '원본 문서가 빠졌는지 확인하세요.'
    finally:
        client.close()


if __name__ == '__main__':
    main()
