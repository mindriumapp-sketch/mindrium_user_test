#!/usr/bin/env python3
"""기존 상담 기록에 검색용 주제어만 추가한다. 원문과 요약은 바꾸지 않는다."""
import argparse
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'app'))
from dotenv import dotenv_values
from pymongo import MongoClient
from core.counseling_memory import summary_terms, transcript_terms


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--env-file', default=str(Path(__file__).resolve().parents[1] / 'app' / '.env'))
    args = parser.parse_args()
    values = dotenv_values(args.env_file)
    if not values.get('MONGO_URI') or not values.get('DB_NAME'):
        raise SystemExit('MONGO_URI와 DB_NAME을 설정해 주세요.')
    client = MongoClient(values['MONGO_URI'], serverSelectionTimeoutMS=7000)
    try:
        db = client[values['DB_NAME']]
        print('DB:', db.name)
        for name in ('counseling_sessions', 'counseling_transcripts'):
            changed = 0
            projection = {'user_id': 1, 'messages': 1} if name.endswith('transcripts') else {
                'user_id': 1, 'main_concern': 1, 'core_thought': 1, 'alternative_thought': 1,
            }
            for doc in db[name].find({'memory_terms': {'$exists': False}}, projection):
                terms = transcript_terms(doc.get('messages', [])) if name.endswith('transcripts') else summary_terms(doc)
                result = db[name].update_one(
                    {'_id': doc['_id'], 'user_id': doc['user_id'], 'memory_terms': {'$exists': False}},
                    {'$set': {'memory_terms': terms}},
                )
                changed += result.modified_count
            print(name, '주제어 추가:', changed)
    finally:
        client.close()


if __name__ == '__main__':
    main()
