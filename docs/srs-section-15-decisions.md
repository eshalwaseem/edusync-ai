# SRS Section 15: decision record for ODT-05

**Status: proposed, pending supervisor approval.** Issue:
[#59](https://github.com/eshalwaseem/edusync-ai/issues/59). Assessed 1 January 2027 against `main`
at `32037ce`.

The repository holds the SRS only as a PDF (`eduSync_AI_SRS_v1.0.pdf`), not its editable source.
This file is the change to Section 15 until someone with the source applies it and exports a new
version. The v1.0 PDF is unchanged.

## Approval

| Field | Value |
|---|---|
| Responsible | Hafsa Hanif, Software Quality Assurance Engineer (assignee of #59) |
| Decision maker | _To be filled in. #59 is labelled "Open decision needing supervisor approval"._ |
| Decision date | _To be filled in when approved_ |
| Evidence of approval | _Link to the comment or minutes_ |

## Decisions

| Tool | In the SRS today | In the repository | Proposed decision | Needs approval |
|---|---|---|---|---|
| GitHub Actions | IF-15; not in the Section 2.5 stack | Working: `.github/workflows/ci.yml` | Use for CI on every pull request and push to `main` | Yes |
| Pytest | Section 2.5 stack | Working: `backend/pyproject.toml`, `backend/tests/` | Keep | No, already in the stack |
| Flutter Test | Section 2.5 stack | Working: `edusync_ai/test/` | Keep | No, already in the stack |
| Locust | Only as the measurement of NFR-001 | Starter scenarios only: `backend/loadtests/`. Not a project dependency, not in CI | Use for load tests, started by hand against a test environment | Yes |

### Justification

- **GitHub Actions:** the code and issues are already on GitHub, and NFR-011, NFR-014, NFR-023 and
  NFR-028 are measured in CI. A failed lint, test or coverage check fails the run.
- **Pytest:** works directly with FastAPI and already enforces the 70% coverage of NFR-028.
- **Flutter Test:** part of the Flutter SDK, so it adds no dependency.
- **Locust:** NFR-001 names a Locust report as its measurement. Scenarios are Python, like the
  backend. It stays out of CI because shared runners give unreliable timings and load
  could reach shared Supabase limits.

## Affected requirements

No status changes until the decision is approved.

| Requirement | Now | After approval |
|---|---|---|
| NFR-001 (95% of non-AI requests within 500 ms, 50 users) | P | **Stays P.** ODT-05 confirms only the tool. The target is decided in OD-05. |
| NFR-028 (70% coverage, tests on every pull request) | P | Proposed C: CI already enforces both. The supervisor must confirm the 70% target. |
| NFR-011, NFR-014, NFR-023 (measured in CI) | C | No change |
| IF-15 | No status | No change; already names GitHub Actions |
| Section 2.5, technology stack | – | Add GitHub Actions and Locust |

## Issues to inform

Not informed yet; do this once the decision is approved.

| Issue | Why |
|---|---|
| [#202](https://github.com/eshalwaseem/edusync-ai/issues/202) QA-06 | Depends on ODT-05. Also waits for OD-05 and DEVOPS-09. |
| [#60](https://github.com/eshalwaseem/edusync-ai/issues/60) OD-05 | Sets the numbers that Locust measures |
| [#349](https://github.com/eshalwaseem/edusync-ai/issues/349) QA-21 | FYP-II load test for NFR-001 |

## Text for the SRS source

**Table 39, ODT-05, Notes** (replace once approved):

> Decided on [date] by [name]: GitHub Actions is used for continuous integration and Locust for load
> testing, in addition to Pytest and Flutter Test. Locust runs by hand against a test environment,
> not in CI. NFR-001 stays P until OD-05 is decided.

**Section 2.5, technology stack:** after "Flutter Test, Pytest and Postman" add "GitHub Actions for
continuous integration; Locust for load testing".

**Revision History:** add a row with the new version, date, author and "ODT-05 decided".

## Completion checklist

- [ ] Supervisor approval recorded above, with date and name
- [ ] SRS source updated and a new PDF exported
- [ ] `locust==2.49.0` added to the backend development requirements
- [ ] NFR-028 status decided
- [ ] Dependent issues informed
