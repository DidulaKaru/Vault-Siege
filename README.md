# Hunter Gate // Universal Treasure Hunt Engine

Hunter Gate is a data-driven, multi-tenant treasure hunt platform. The
project transforms hardcoded, narrative puzzle scripts into a universal,
parameterized workflow engine where:

- **Architects (Admins)** dynamically configure hunts, manage stages, and set
  validation strategies.
- **Hunters (Teams)** join using an `access_code` and progress through sequential
  challenges with isolated team state.

## Repository layout

- `client/` contains the React frontend, Nginx configuration, and frontend tests.
- `server/` contains the Express API, PostgreSQL schema, and backend tests.
- `docker-compose.yml` starts the local development stack.
- `Jenkinsfile` builds and publishes the Docker Hub images.
- `jenkins/Jenkinsfile.azure` runs the Azure deployment pipeline.
- `infra/azure/` contains the Terraform and Ansible deployment configuration.

See the [architecture reference](docs/architecture.md) for the database schema,
API contract, and UI design.

## Local Docker Setup

Install Docker Engine with Compose. Bun 1.4.4 and Node.js 22 are used for local
checks; Dockerfiles use Node.js 22 and npm for installation and builds.

If you do not have a root .env, copy .env.example to .env. Keep your existing
.env and database volume when updating. Set all variables in the template.
POSTGRES_USER, POSTGRES_PASSWORD and POSTGRES_DB must match an existing volume's
credentials; changing these values does not update an existing PostgreSQL user.
Use URL-safe database credentials, or percent-encode special characters in the
DATABASE_URL expression in Compose. Never put secrets in VITE_API_URL; Vite
includes that value in the public frontend build.

Run from the repository root:

```bash
docker compose config --quiet
docker compose up --build -d
docker compose ps -a
docker compose logs --tail=100 db-init backend frontend
curl --fail http://localhost:5000/health
curl --fail --head http://localhost:8080/
```

Open http://localhost:8080/ for players and http://localhost:8080/admin for
administration. The browser API remains http://localhost:5000. Rebuild the
frontend after changing VITE_API_URL.

A fresh database seeds admin username `admin` with ADMIN_PASSWORD, a sample
hunt, and team code `HUNTER-001`. The initial puzzle answers are `go` and
`2026`. Existing databases retain their accounts, passwords, puzzles and team
progress; ADMIN_PASSWORD does not reset an existing account. A query failure
or partial schema stops initialization without seeding.

For the demonstration, log in as admin, create/edit/delete a test puzzle, then
log in as a player and submit answers. Refresh after completion to verify the
completion screen. A completed team remains completed when new stages are added.
To test persistence without removing any data:

```bash
docker compose restart db backend frontend
docker compose ps -a
curl --fail http://localhost:5000/health
```

After services recover, confirm your puzzle edits and team progress remain.
Do not remove the `postgres_data` volume.

## Azure Deployment

The Docker Hub job publishes the images. The separate Azure Jenkins job uses
Terraform to provision an Ubuntu VM and Ansible to run a selected image build
with Docker Compose. See the [Azure deployment guide](docs/azure-deployment.md)
for Jenkins setup and the first deployment.

## Local Checks and Development

```bash
cd server
bun install --frozen-lockfile
bun run test
cd ../client
bun install --frozen-lockfile
bun run test
bun run lint
bun run build
```

Backend regressions use an isolated in-memory PostgreSQL engine (PGlite), with
serialized test connections. They never connect to your configured database.
They verify application SQL and duplicate-request behavior; real PostgreSQL
multi-connection locking and Docker persistence still require the Docker checks.

For development outside Docker, supply DATABASE_URL, JWT_SECRET and
ADMIN_PASSWORD to the backend environment. With a separate locally reachable
PostgreSQL instance and the root .env configured for it:

```bash
cd server
bun --env-file=../.env run db:init
bun --env-file=../.env run dev
# In another terminal:
cd client
bun --env-file=../.env run dev
```

Compose does not publish the database port. The root template's localhost
DATABASE_URL is for a separate host PostgreSQL instance; Compose supplies its
own URL using the `db` service name.

See the [local audit](docs/audit.md) for confirmed defects, verification results and limits.
