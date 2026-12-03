# Vault Siege architecture

## System Vision and Architecture

The application is structured into three cleanly separated tiers:

```text
[ Hunter UI (/) ]         [ Architect UI (/admin) ]
          │                             │
          └──────────────┬──────────────┘
                         │ HTTP / REST
                         ▼
                 [ Express API Server (:5000) ]
                 ├── /api/v1/play   (Team progression and verification)
                 └── /api/v1/admin  (Puzzle and hunt orchestration)
                         │
                         ▼ TCP (:5432)
                 [ PostgreSQL Database ]
```

### Core Architectural Invariants

1. **Decoupled State Machine:** Progression state and puzzle definitions
   reside in PostgreSQL, while answer validation and state transitions are
   orchestrated by Node.js via `server/services/validator.js`.
2. **Universal Puzzle Contract:** Every challenge follows a uniform
   input-and-verify lifecycle:
   - Prompt and optional hint
   - Validator strategy (`EXACT_MATCH`, `CASE_INSENSITIVE`, `REGEX`,
     `HASH_SHA256`)
   - Target answer or hash
3. **Zero Solution Leakage:** Endpoints consumed by players
   (`/api/v1/play/*`) strictly project public fields (`title`,
   `prompt_text`, `hint_text`, `stage_order`). Validation types and target
   answers must never cross the network boundary to the player.
4. **Isolated Team Progression:** Every participating party maintains an
   independent `current_stage_order` index, allowing teams to compete
   asynchronously on the same active hunt.
5. **Multi-Hunt Readiness:** The schema supports multiple hunts, while active
   hunt management is currently handled at initialization and database level.

---

## Database Schema (PostgreSQL)

```sql
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- Active Hunt Metadata
CREATE TABLE hunts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title VARCHAR(120) NOT NULL,
    is_active BOOLEAN DEFAULT true,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Admin Accounts
CREATE TABLE admins (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    username VARCHAR(50) UNIQUE NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Universal Puzzle Stages
CREATE TYPE validation_strategy AS ENUM (
    'EXACT_MATCH',
    'CASE_INSENSITIVE',
    'REGEX',
    'HASH_SHA256'
);

CREATE TABLE puzzles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    hunt_id UUID NOT NULL REFERENCES hunts(id) ON DELETE CASCADE,
    stage_order INT NOT NULL,
    title VARCHAR(100) NOT NULL,
    prompt_text TEXT NOT NULL,
    hint_text TEXT,
    validator_type validation_strategy NOT NULL DEFAULT 'CASE_INSENSITIVE',
    validation_target TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    CONSTRAINT uq_hunt_stage UNIQUE(hunt_id, stage_order)
);

-- Hunter Parties and Progression
CREATE TABLE teams (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    hunt_id UUID NOT NULL REFERENCES hunts(id) ON DELETE CASCADE,
    team_name VARCHAR(60) NOT NULL,
    access_code VARCHAR(120) NOT NULL,
    current_stage_order INT NOT NULL DEFAULT 1,
    is_completed BOOLEAN DEFAULT false,
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    CONSTRAINT uq_hunt_team UNIQUE(hunt_id, team_name),
    CONSTRAINT uq_hunt_access_code UNIQUE(hunt_id, access_code)
);
```

---

## API Contract Reference

### Player Routes (`/api/v1/play`)

- **`POST /login`**: Accepts `{ "access_code": "..." }` and returns a
  signed Team JWT with a flat team session payload:

  ```json
  {
    "token": "...",
    "teamId": "...",
    "huntId": "...",
    "teamName": "...",
    "currentStageOrder": 1,
    "completed": false
  }
  ```
- **`POST /join`**: Accepts `{ "huntId": "...", "teamName": "..." }` to create a
  team in an active hunt. Returns a random `accessCode` for future login.
  Existing team names return 409; resume them through `/login` with their code.
- **`GET /stage`** *(protected by Team JWT)*: Returns
  `{ stage_order, title, prompt_text, hint_text }` for the authenticated
  team, or `{ completed: true }` after completion. Deleted current stages
  recover to the next existing stage; empty hunts return 404 without completion.
- **`POST /submit`** *(protected by Team JWT)*: Accepts
  `{ "submission": "..." }`, `{ "answer": "..." }`, or `{ "input": "..." }`.
  Every submission must also include `stage_order` from the displayed puzzle;
  stale stage numbers return 409 to prevent duplicate submissions advancing twice.
  Evaluates the answer against the stage validator. On success, advances
  `current_stage_order` and returns
  `{ success: true, completed: boolean, currentStageOrder: number }`.

### Admin Routes (`/api/v1/admin`)

- **`POST /login`**: Accepts
  `{ "username": "...", "password": "..." }` and returns an Admin JWT.
- **`GET /puzzles`** *(protected by Admin JWT)*: Lists all stages and
  validation parameters for the selected or active hunt.
- **`POST /puzzles`** *(protected by Admin JWT)*: Creates a stage. If
  `hunt_id` or `stage_order` is omitted, the active hunt and next stage number
  are used. Invalid stages return 400 and duplicates return 409.
- **`PUT /puzzles/:id`** and **`PATCH /puzzles/:id`** *(protected by Admin
  JWT)*: Update stage parameters.
- **`DELETE /puzzles/:id`** *(protected by Admin JWT)*: Removes a stage.

---

## UI Design Specification

- **Theme inspiration:** Dark fantasy “System UI” (Solo Leveling aesthetic).
- **Surfaces and accents:** The current styling uses a `#0b1120` slate
  background with dark, high-contrast accents and cyan status treatments.
- **Client routing:**
  - `/`: Hunter Gate `access_code` entry and active quest interface.
  - `/admin`: Architect Console login and puzzle management dashboard.
