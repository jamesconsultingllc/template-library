# Agent Instructions

> **Universal directives for all AI agents working in this repository.**
> Stack-specific rules live in [src/AGENTS.md](src/AGENTS.md) — closest file wins per the [AGENTS.md spec](https://agents.md/).

## Variables

| Variable | Description | Example (Windows) | Example (macOS/Linux) |
|----------|-------------|--------------------|-----------------------|
| `${REPOS_ROOT}` | Root directory where tools/repos are cloned | `E:\tools` | `~/tools` |

> **Setup**: Set the `REPOS_ROOT` environment variable on your machine, or mentally substitute the correct path when reading these instructions.

---

## Vertical Slice Implementation

**Implement features as vertical slices — UI to datastore — not horizontal layers.**

When building a feature, complete the full stack for that feature before starting the next:

```
UI Component → API Client / Hook → API Endpoint → Service Layer → Data Access → Database Schema
```

### Rules

1. **One feature at a time** — Finish the entire vertical before moving on
2. **Start from the outside in** — Define the user-facing contract (UI/API shape) first, then work inward
3. **Tests at every layer** — Each slice includes tests for UI, API, service, and data access
4. **Commit per slice** — Each vertical slice should be a single, deployable commit
5. **No partial layers** — Never build "all the API endpoints" then "all the UI" — that's horizontal

### Workflow

```
1. Define the user story / acceptance criteria
2. Write BDD feature file (.feature) for the slice
3. Build UI component (with mock data / stub API)
4. Build API endpoint + service layer
5. Build data access + schema migration
6. Wire everything together
7. Run full vertical test suite (unit + integration + E2E)
8. Commit
```

---

## Workflow: Plan Before Coding

**STOP and PLAN before writing any code.**

1. **Understand the task** — Read the task/issue thoroughly
2. **Check ADO work items** — If using Azure DevOps, read the work item description and acceptance criteria
3. **Review existing code** — Understand the current implementation and patterns
4. **Plan the approach** — Outline what files need changes and why
5. **Only then implement** — One vertical slice at a time

---

## Session Management

### Maintain a `session.md` File

Every project should have a `session.md` (or `docs/session.md`) tracking:
- **Last completed task** — Work item ID, title, commit hash
- **Current task** — What's in progress
- **Next tasks** — What's queued up
- **Blockers** — Any issues preventing progress
- **Notes** — Important decisions or context

### When Starting Work

1. **Read `session.md`** to understand where we left off
2. **Read the ADO work item** (if applicable) for full context
3. **Update status** as you progress

### When Finishing a Task

1. **Update `session.md`** — Mark task complete with commit hash
2. **Prompt for next work** — Always end with a clear prompt:
   > *Task 474 is complete. The next task is **Task 475 - [title]**. Ready to proceed?*
3. **Never silently finish** — The user should always know what comes next

---

## Development Methodology: BDD/TDD First

**NO CODE WITHOUT TESTS FIRST.** This is non-negotiable.

### Implementation Order

```
Write failing test → Write minimum code to pass → Refactor
```

1. **BDD**: Write Gherkin `.feature` files defining expected behavior BEFORE implementation
2. **TDD**: Write unit tests that fail BEFORE writing production code
3. **Red-Green-Refactor**: Fail first, pass minimally, then clean up
4. **No exceptions**: Even "simple" changes get tests first

### Test Coverage

- **90% minimum** code coverage for all new code
- Unit tests for ALL business logic
- Integration tests for ALL API endpoints
- Security tests for EVERY endpoint
- Accessibility tests for EVERY UI component
- E2E tests for critical user flows (at least the happy path per vertical slice)

---

## Security Requirements (OWASP)

All code must follow **OWASP WSTG v4.2** and address **OWASP Top 10:2025**.

**References:**
- OWASP WSTG v4.2: https://owasp.org/www-project-web-security-testing-guide/v42/
- OWASP Top 10:2025: https://owasp.org/Top10/2025/
- **OWASP Cheat Sheet Series** (local): `${REPOS_ROOT}/owasp-cheatsheets/cheatsheets/`
- **OWASP Cheat Sheet Series** (web): https://cheatsheetseries.owasp.org/

### OWASP Cheat Sheets (Consult Before Implementation)

**Local copies are available at `${REPOS_ROOT}/owasp-cheatsheets/cheatsheets/`** — use these for faster, offline access.

| Feature Area | Local Cheat Sheet File |
|--------------|------------------------|
| **Authentication** | `Authentication_Cheat_Sheet.md`, `Password_Storage_Cheat_Sheet.md`, `Session_Management_Cheat_Sheet.md`, `Multifactor_Authentication_Cheat_Sheet.md` |
| **Authorization** | `Authorization_Cheat_Sheet.md`, `Access_Control_Cheat_Sheet.md`, `Insecure_Direct_Object_Reference_Prevention_Cheat_Sheet.md` |
| **Input Validation** | `Input_Validation_Cheat_Sheet.md`, `Injection_Prevention_Cheat_Sheet.md` |
| **SQL/Database** | `SQL_Injection_Prevention_Cheat_Sheet.md`, `Query_Parameterization_Cheat_Sheet.md`, `Database_Security_Cheat_Sheet.md` |
| **XSS Prevention** | `Cross_Site_Scripting_Prevention_Cheat_Sheet.md`, `DOM_based_XSS_Prevention_Cheat_Sheet.md`, `DOM_Clobbering_Prevention_Cheat_Sheet.md` |
| **CSRF Protection** | `Cross-Site_Request_Forgery_Prevention_Cheat_Sheet.md` |
| **API Security** | `REST_Security_Cheat_Sheet.md`, `GraphQL_Cheat_Sheet.md`, `Web_Service_Security_Cheat_Sheet.md` |
| **Cryptography** | `Cryptographic_Storage_Cheat_Sheet.md`, `Key_Management_Cheat_Sheet.md`, `Transport_Layer_Security_Cheat_Sheet.md` |
| **File Handling** | `File_Upload_Cheat_Sheet.md` |
| **Error Handling** | `Error_Handling_Cheat_Sheet.md` |
| **Logging** | `Logging_Cheat_Sheet.md`, `Logging_Vocabulary_Cheat_Sheet.md` |
| **HTTP Security** | `HTTP_Headers_Cheat_Sheet.md`, `HTTP_Strict_Transport_Security_Cheat_Sheet.md`, `Content_Security_Policy_Cheat_Sheet.md` |
| **Multi-Tenancy** | `Multi_Tenant_Security_Cheat_Sheet.md` |
| **Secrets** | `Secrets_Management_Cheat_Sheet.md` |
| **Microservices** | `Microservices_Security_Cheat_Sheet.md`, `Docker_Security_Cheat_Sheet.md`, `Kubernetes_Security_Cheat_Sheet.md` |
| **AI/LLM** | `AI_Agent_Security_Cheat_Sheet.md`, `LLM_Prompt_Injection_Prevention_Cheat_Sheet.md`, `Secure_AI_Model_Ops_Cheat_Sheet.md` |
| **CI/CD** | `CI_CD_Security_Cheat_Sheet.md`, `Software_Supply_Chain_Security_Cheat_Sheet.md` |
| **Cloud/IaC** | `Secure_Cloud_Architecture_Cheat_Sheet.md`, `Infrastructure_as_Code_Security_Cheat_Sheet.md`, `Serverless_FaaS_Security_Cheat_Sheet.md` |
| **Threat Modeling** | `Threat_Modeling_Cheat_Sheet.md`, `Attack_Surface_Analysis_Cheat_Sheet.md`, `Abuse_Case_Cheat_Sheet.md` |

### OWASP Top 10:2025 Compliance

| Rank | Vulnerability | Key Mitigations |
|------|---------------|-----------------|
| **A01** | Broken Access Control | Deny by default, verify ownership, log failures |
| **A02** | Security Misconfiguration | Security headers, remove unused features |
| **A03** | Software Supply Chain Failures | Verify packages, use lockfiles, audit deps |
| **A04** | Cryptographic Failures | AES-256, Argon2id, TLS 1.2+, no hardcoded secrets |
| **A05** | Injection | Parameterized queries, input validation |
| **A06** | Insecure Design | Threat modeling, secure design patterns |
| **A07** | Authentication Failures | MFA, rate limiting, secure sessions |
| **A08** | Software/Data Integrity | Verify signatures, validate serialized data |
| **A09** | Logging & Alerting Failures | Log security events, protect logs |
| **A10** | Mishandling Exceptions | No stack traces leaked, fail securely |

### Security Checklist (Pre-Merge)

- [ ] All endpoints verify resource ownership (no IDOR)
- [ ] Security headers configured, no debug info in prod
- [ ] Dependencies audited, lockfiles used
- [ ] Strong encryption, no hardcoded secrets
- [ ] Parameterized queries, no XSS
- [ ] Threat model reviewed for new features
- [ ] Auth has rate limiting, secure session config
- [ ] Serialized data validated, signatures verified
- [ ] Security events logged (auth failures, access denied)
- [ ] Exceptions handled securely, no stack traces leaked

---

## Observability: Telemetry, Metrics & Logging

**Every application must be observable.** If you can't measure it, you can't fix it.

### Guiding Principles

1. **Instrument from day one** — Don't bolt on observability after launch
2. **Use OpenTelemetry (OTel)** — Prefer the vendor-neutral standard for traces, metrics, and logs
3. **Correlate everything** — Every log, metric, and trace must share a correlation/trace ID
4. **Structured over unstructured** — Always emit structured (key-value) logs, never free-text strings
5. **Low-cardinality metrics** — Labels must be bounded. Never use user IDs, request IDs, or URLs as metric labels

### Log Levels

| Level | When to use |
|-------|-------------|
| `Trace` | Ultra-verbose diagnostics — off in production |
| `Debug` | Developer-useful detail (cache hit/miss) — off in production by default |
| `Information` | Normal operations worth recording (request completed, job ran) |
| `Warning` | Unexpected but recoverable (retry, fallback, deprecated usage) |
| `Error` | Failure affecting the current operation but not the process |
| `Critical/Fatal` | Process-level failure, crash, unrecoverable state |

### What to Log

- Request start/end with duration
- Authentication and authorization outcomes (success and failure)
- External dependency calls (database, HTTP, queue) with duration and status
- Background job start/complete/fail
- Configuration changes at startup
- Feature flag evaluations

### What NEVER to Log

- Passwords, tokens, API keys, secrets
- Full credit card or SSN numbers
- PII unless explicitly consented and pseudonymized
- Request/response bodies in production (unless redacted)
- Health-check noise at `Information` level

### Distributed Tracing Rules

- Propagate trace context (`traceparent` / W3C Trace Context) across all service boundaries
- Create spans for every meaningful unit of work
- Add span attributes for domain-relevant data
- Record errors on spans — set status to `Error` and attach exception details
- Name spans clearly — `POST /api/orders`, `sql SELECT orders`

### Metrics Rules

- Use OTel instruments: Counter, Histogram, UpDownCounter, Gauge
- Name with dots following OTel semantic conventions
- Keep labels low-cardinality
- Capture **RED** metrics for services: Rate, Errors, Duration
- Capture **USE** metrics for resources: Utilization, Saturation, Errors

### Standard Metrics (Every Service)

| Metric | Type | Labels | Purpose |
|--------|------|--------|---------|
| `http.server.request.duration` | Histogram | `method`, `route`, `status_code` | Request latency |
| `http.server.active_requests` | UpDownCounter | `method`, `route` | Concurrency |
| `app.errors.total` | Counter | `type`, `operation` | Error rate |
| `db.client.operation.duration` | Histogram | `operation`, `collection` | DB latency |
| `app.queue.depth` | Gauge | `queue_name` | Queue backlog |
| `app.cache.hit_ratio` | Gauge | `cache_name` | Cache effectiveness |

### Health Checks

- Expose `/health` and `/ready` endpoints
- `/health` — Is the process alive?
- `/ready` — Can it serve traffic?
- Do not log health-check requests at `Information` level

### Alerting

| Severity | Meaning | Response |
|----------|---------|----------|
| **P1 / Critical** | Service down, data loss risk | Immediate page |
| **P2 / High** | Degraded for many users | Respond within 30 min |
| **P3 / Medium** | Degraded for some users | Respond within business hours |
| **P4 / Low** | Cosmetic or informational | Next sprint |

### Observability Checklist (Pre-Merge)

- [ ] Structured logging with correlation IDs on all new code paths
- [ ] No sensitive data in logs, traces, or metric labels
- [ ] Distributed tracing spans for external calls
- [ ] RED metrics for new endpoints/operations
- [ ] Health-check endpoints implemented and tested
- [ ] Log levels used correctly
- [ ] Alerts defined for critical failure paths with runbook links

---

## Code Documentation

- All public methods/classes: purpose, parameters, return values, exceptions
- Complex logic: inline comments for non-obvious algorithms
- Public APIs: request/response examples
- Configuration: all environment variables documented

---

## GitFlow Branching

**Every library created from this template uses GitFlow.** This repository,
`template-library`, does not. Its changes branch from `main` and merge back to `main`.

Before a new library's first pull request, run `bash scripts/setup-gitflow.sh`
(see "One-time setup per repository" below). It creates `develop` and protects
`main` and `develop`. If `develop` is missing, run the script; never open a
feature PR against `main` instead.

**Always create feature branches from `develop`, never from `main`.** Only
`release/*` and `hotfix/*` branches merge to `main`.

| Branch Type | Create From | Merge To | Pattern |
|-------------|-------------|----------|---------|
| `feature/*` | `develop` | `develop` | `feature/descriptive-name` |
| `bugfix/*` | `develop` | `develop` | `bugfix/descriptive-name` |
| `release/*` | `develop` | `main` + `develop` | `release/x.y.z` |
| `hotfix/*` | `main` | `main` + `develop` | `hotfix/x.y.z` |

---

## CI, Versioning and Release

The template ships the same pipeline as `jamesconsultingllc/james-consulting-core`.

| File | What it does |
|------|--------------|
| `.github/workflows/ci.yml` | Build and test on Ubuntu, Windows and macOS for every push and PR; signed RC packages from `release/**`; signed stable packages and a GitHub Release from `v*` tags |
| `.github/workflows/code-inspection.yml` | JetBrains InspectCode (the Rider/ReSharper engine) on the `.cs` files a PR changes |
| `.github/dependabot.yml` | Weekly NuGet and GitHub Actions updates |
| `.config/dotnet-tools.json` | Pins `nbgv` and `jb` so CI and every machine run the same versions |
| `scripts/find-solution.sh` | Finds the single `*.sln`/`*.slnx` under `src/` or the root (override with the `SOLUTION` repository variable) |
| `scripts/setup-hooks.ps1`, `.githooks/pre-commit` | Runs the same InspectCode check before each commit; run `pwsh scripts/setup-hooks.ps1` once per clone |

The pre-commit hook inspects a temporary local copy of the Git index. Unstaged
edits and untracked files stay in place even if inspection is interrupted.

**Rules**

- Keep the workflow file name `ci.yml`: NuGet Trusted Publishing matches on it.
- Versions come from `version.json` (Nerdbank.GitVersioning). Never set
  `<Version>` in a project file.
- Bump the `nbgv` tool and the `Nerdbank.GitVersioning` package together so CI version computation and builds use the same version.
- CI packs every packable project in the solution. Set
  `<IsPackable>false</IsPackable>` on test, benchmark and sample projects.
- Pin every action to a commit SHA, with the version in a comment.
- Self-hosted runners must be version 2.327.1 or newer for the Node.js 24 actions.
- The Linux PR job checks changed-line coverage independently of Sonar. The
  self-hosted Linux runner needs Python 3.10+ with `venv` and pip; the job
  installs `diff-cover` in a temporary environment rather than globally.
- The Linux inspection job installs PowerShell as a job-local .NET tool when
  `pwsh` is not already on the runner's PATH.

**Releasing**

1. Branch `release/x.y.z` from `develop` and set `version.json` to
   `x.y.z-rc.{height}`. Each push publishes a signed `x.y.z-rc.N` package to
   nuget.org; CI refuses a bare `-rc`, which would give every push the same
   version.
2. Merge to `main` with `version.json` set to `x.y.z`, then tag `vx.y.z` on
   `main`. CI checks the tag equals nbgv's version and is on `main`, then
   publishes the signed package and creates a GitHub Release.
3. Merge `main` back to `develop` and bump `version.json` to the next
   `-alpha.{height}` version.

**One-time setup per repository** (can't be done from code):

After creating a repository from this template, run `bash scripts/setup-gitflow.sh` once from its clone (requires Git, authenticated GitHub CLI and repository administration permission). It creates and pushes `develop` from `main` if missing, makes `develop` the default branch, and creates or updates `gitflow-main` and `gitflow-develop` rulesets requiring PRs and the four CI checks while blocking force pushes and deletion. Re-running is safe; it leaves existing branches unchanged. Owner and repository are inferred from `origin`, or supplied as `bash scripts/setup-gitflow.sh OWNER REPO`; the arguments must identify that remote. In both modes, the GitHub CLI host is taken from `origin`, including enterprise hosts.

GitHub has no rulesets or branch protection for private repositories on the Free plan. There the script still creates `develop` and makes it the default branch, then warns that `main` and `develop` are unprotected and exits successfully. GitFlow is then followed by convention only. Re-run the script after upgrading the plan or making the repository public to add the rulesets.

| Item | Where |
|------|-------|
| `release` environment | Repository settings → Environments |
| `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` secrets | `release` environment |
| Federated credential, subject `repo:<owner>/<repo>:environment:release`, issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange` | Entra app behind `AZURE_CLIENT_ID` |
| `TRUSTED_SIGNING_ENDPOINT`, `TRUSTED_SIGNING_ACCOUNT`, `TRUSTED_SIGNING_PROFILE` variables (optional `SIGN_TOOL_VERSION`) | Repository or environment variables |
| Trusted Publishing policy for this repo and `ci.yml`, and the `NUGET_USER` secret (the nuget.org user who created the policy) | nuget.org account settings |
| Optional: `SONAR_TOKEN` secret, `SONAR_PROJECT_KEY` and `SONAR_ORG` variables | Repository settings |
| Self-hosted runners (the default): build, test and inspection run on the org's self-hosted runners (labels `self-hosted, Linux, X64`; `self-hosted, macOS`; `self-hosted, Windows, X64`). The repo must be allowed in the runner group, and the Windows runner account needs Git for Windows on PATH. Jobs install .NET into a per-user cache (`~/.local/share/jamesconsulting-ci` or `%LOCALAPPDATA%\jamesconsulting-ci`), so the runner needs no admin rights. Set the `SELF_HOSTED_RUNNERS` repository variable to `false` to use GitHub-hosted runners instead. Fork PRs and publishing always use GitHub-hosted runners | Runner group settings; repository variables |
| Optional: `SOLUTION` variable when the repo has more than one solution; `STABLE_BRANCH` when the stable branch isn't `main` | Repository variables |

---

## Azure DevOps Integration

### Before Starting a Task

1. **Assign the work item** to the user
2. **Move to In Progress**
3. **Read the work item description** and acceptance criteria

### Task Workflow

1. Read the work item before starting implementation
2. Reference work item IDs in commits and PRs
3. Update work item status as you progress
4. Link commits/PRs to work items

---

## Core Principles (Priority Order)

1. **Vertical Slices** — Implement features UI-to-datastore, not layer-by-layer
2. **BDD/TDD** — Tests first, always
3. **Security First** — Designed into every feature from the start
4. **Accessibility** — WCAG 2.1 AA minimum, semantic HTML
5. **Localization** — All user-facing text localizable
6. **Mobile Responsiveness** — Mobile-first CSS approach
7. **Documentation** — Document all public APIs
8. **Observability** — Structured logging, metrics, telemetry
9. **SOLID Principles** — Clean architecture, dependency inversion
10. **DRY** — Extract reusable components, services, and utilities
