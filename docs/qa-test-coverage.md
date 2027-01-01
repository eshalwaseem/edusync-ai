# Isolation, schema and validation tests (QA-01, QA-02, QA-03)

Issues #126, #127 and #128. CI runs all three files in the database job.

| Task | Requirement | Tests | What is checked |
|---|---|---|---|
| QA-01 | NFR-014, FR-014, AC-TEN-1 | `backend/tests/test_cross_university_db.py` | Every endpoint, called by a student, teacher and administrator of one university, also while naming the other one in the query, body and headers. No identifier of the other university in any answer, none of its rows changed in any table, and the same answers after it grows or is suspended |
| QA-02 | NFR-015, FR-047 | `backend/tests/test_tenant_schema_db.py`, `test_rls_db.py` | Required and existing `university_id` on every table, composite keys, unique rules per university, refused links between universities, and that `tenant_schema_violations()` finds each kind of mistake |
| QA-03 | NFR-012 | `postman/edusync-ai.postman_collection.json`, sent by `backend/tests/test_postman_collection_db.py` | Valid and invalid requests for every endpoint: missing, wrong type, format, length, values, tokens, and manipulated role or university |

## Limits

- No table links two records of university data yet, so refused links are tested with temporary
  tables that use the real `profiles` key.
- The collection was checked through Pytest, with a stand-in for Supabase Auth. It has not been
  run in the Postman application against a deployed backend.
- Courses, users, materials and AI endpoints do not exist yet. The tests fail when an endpoint
  is added without being included.

## Defects found and fixed

| Input | Before | Now |
|---|---|---|
| Null character in the sign-in email, the university code at lookup, or the profile name | 500 | 422 `validation_failed` |
| Line break in the profile name | Saved | 422 `validation_failed` |

## Run

```
cd backend
TEST_SUPABASE_DATABASE_URL=... pytest tests/test_cross_university_db.py tests/test_tenant_schema_db.py tests/test_postman_collection_db.py
```

Use a test database only. The tests remove what they add.
