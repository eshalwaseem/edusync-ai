# Secrets (NFR-011, SEC-12)

Secrets live only in environment variables or a secret store, never in the repository or the app.

## Where each one lives

| Secret | Variable | Used by |
|---|---|---|
| Supabase service role key | `SUPABASE_SERVICE_ROLE_KEY` | Backend, provisioning script |
| Supabase JWT secret (legacy projects) | `SUPABASE_JWT_SECRET` | Backend |
| Database password | `DATABASE_URL`, `DOCKER_DATABASE_URL` | Backend |
| LLM provider key | added with the AI module | Backend |
| FCM service account | added with the notifications module | Backend |

- **On your PC:** `backend/.env`, copied from `backend/.env.example`. Git ignores it.
- **On the server:** the hosting provider's environment variables or secret store.
- **In CI:** GitHub Actions secrets. No job needs one today.
- **In the app:** `edusync_ai/env/*.json` holds only the API URL, Supabase URL and anon key.
  Anyone can read these from the installed app, so never add a secret there.

When you add a setting to `backend/app/core/config.py`, use `SecretStr` for a secret and add the
variable to `.env.example` without a value. A test fails if a setting is missing there.

## Secret scan

The CI job **Secret scan** runs [gitleaks](https://github.com/gitleaks/gitleaks) over the whole git
history on every pull request. To run it before you push (needs Docker):

```bash
docker run --rm -v "$PWD:/repo" ghcr.io/gitleaks/gitleaks:v8.30.1 git /repo --redact -v
```

If it reports a made-up test value, add that exact value to `.gitleaks.toml` and explain why in the
pull request.

## Rotate a key

The backend reads secrets at start-up, so rotation needs no code change:

1. Create the new key at the provider. Where possible, keep the old one working for now.
2. Update the variable on the server and in each developer's `.env`.
3. Restart the backend. Check `GET /api/v1/health` and sign in once.
4. Revoke the old key at the provider.

| Key | Where to rotate it | Note |
|---|---|---|
| Supabase keys | Dashboard: Project Settings > API Keys / JWT Keys | Changing the legacy JWT secret also replaces the anon and service role keys and signs everyone out. Update the app's anon key too. |
| Database password | Dashboard: Database settings | The old password stops working at once |
| LLM provider key | The provider's console | |
| FCM service account | Google Cloud console: IAM > Service accounts > Keys | |

## If a secret was committed

Rotate it **immediately**. Deleting the line or the commit is not enough: the value stays in the
history and in other people's copies.
