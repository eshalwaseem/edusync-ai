# Postman collection (QA-03, NFR-012)

`edusync-ai.postman_collection.json` holds valid and invalid requests for every endpoint. Each
request has a test that checks the status and error code it must answer.

## Run in Postman

1. Import the collection and set `baseUrl`. Use a local or test backend, never production.
2. Fill in the **current** value (not the shared initial value, which is exported with the
   file) of `student_email`, `student_password`, `student_new_password`, `admin_email` and
   `admin_password`. Use test accounts of `university_code` that already chose their own
   password. `student_new_password` is any other valid password.
3. Run the folder "1. Sign in" first; it saves both tokens. Then run the rest.

"Change own password" is followed by "Change it back": run both. "Change own name" and "Save
sign-in policy" change the test account and its university. Sign-in allows 60 requests a minute
per address, so wait a minute between two full runs.

## Run without Postman

`backend/tests/test_postman_collection_db.py` sends the same requests to the application with a
test database and a stand-in for Supabase Auth. CI runs it on every pull request.

```
cd backend
TEST_SUPABASE_DATABASE_URL=... pytest tests/test_postman_collection_db.py
```

## When an endpoint is added

Add one valid request and the invalid ones to the collection. The test fails until it is there.
Never save a password or token in the file; a test checks that these variables are empty.
