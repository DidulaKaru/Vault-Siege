# Vault Siege CI/CD

Two Jenkins pipelines build and release the application. They are kept separate
so a failure can be traced to either the build or the deployment. The Jenkins
controller and the `rootless-docker` agent both run on the lab computer.

| Pipeline | Script | Starts | Result |
| --- | --- | --- | --- |
| CI | [`Jenkinsfile`](../Jenkinsfile) | GitHub push webhook | Tested images on Docker Hub |
| CD | [`jenkins/Jenkinsfile.azure`](../jenkins/Jenkinsfile.azure) | Manual run with parameters | Azure infrastructure or a live release |

Both jobs use **Pipeline script from SCM**, so Jenkins clones this repository
to read the pipeline script. The CI stages then build from a separate project
folder on the lab computer (`REPO_DIR`), which the first stage updates.

## Diagram

An editable draw.io version is in [`ci-cd.drawio`](ci-cd.drawio).

Solid arrows show flow and data. Dashed arrows show manual input and failures.

```mermaid
flowchart TB
    dev([Developer]) -->|git push| gh[GitHub repository]

    subgraph lab["Lab computer: Jenkins controller and rootless-docker agent"]
        subgraph ci["CI pipeline: Jenkinsfile"]
            c1[1. Update source code] --> c2[2. Verify project]
            c2 --> c3[3. Test]
            c3 --> c4[4. Prepare .env]
            c4 --> c5[5. Build and start]
            c5 --> c6[6. Health checks]
            c6 --> c7[7. Push to Docker Hub]
        end

        subgraph cd["CD pipeline: Jenkinsfile.azure"]
            d1[Checkout and validate parameters] --> d2[Terraform init and validate]
            d2 --> action{ACTION}
            action -->|Plan| plan[Terraform plan]
            action -->|Provision| apply[Terraform plan and apply]
            action -->|Deploy| out[Read VM IP and domain]
            out --> ansible[Ansible deploy]
            ansible --> smoke[HTTPS smoke tests]
        end

        cifail[Show container logs]
        cdfail[Stop and delete workspace]
    end

    gh -->|push webhook| c1
    gh -->|checkout| d1
    operator([Operator]) -.->|ACTION and IMAGE_TAG| d1

    c7 -->|push images| hub[(Docker Hub)]
    state[(Azure Blob: Terraform state)] <--> d2

    ci -.->|failure| cifail
    cd -.->|failure| cdfail

    subgraph azure["Azure resource group"]
        subgraph vm["VM: vault-siege, Docker Compose"]
            caddy[Caddy] --> frontend[Frontend: Nginx]
            frontend -->|/api/| backend[Backend: Express]
            backend --> db[(PostgreSQL)]
            dbinit[db-init: runs once] --> db
        end
    end

    apply -->|create resources| azure
    ansible -->|SSH port 22| vm
    hub -->|pull images| vm
    users([Players and admin]) -->|HTTPS port 443| caddy
    smoke -->|HTTPS| caddy
```

## CI pipeline

| Stage | What it does |
| --- | --- |
| Update source code | Fast-forwards the clone on the lab computer to `origin/main` |
| Verify project | Checks that the Compose file and both Dockerfiles exist |
| Test | In `node:22-alpine`: server tests; client lint, tests and build |
| Prepare `.env` | Uses the existing file, or creates one from `.env.example` |
| Build and start | Rebuilds and starts the Compose stack |
| Health checks | Requests `localhost:5000/health` and the frontend on port 8083 |
| Push to Docker Hub | Pushes both images, tagged with the build number and `latest` |

After every run the stack is stopped and temporary files are removed. Database
volumes are kept. On failure, the last 100 log lines per container are printed.

### Webhook

The trigger is configured in GitHub and in the Jenkins job, not in the
`Jenkinsfile`. GitHub must be able to reach the Jenkins webhook URL from the
internet. Outbound internet access on the lab computer is not enough for this.
Check **Settings → Webhooks → Recent Deliveries** in the GitHub repository to
confirm that deliveries succeed.

## CD pipeline

| `ACTION` | Stages run | Effect |
| --- | --- | --- |
| `Plan` | Checkout, Terraform | Previews Azure changes |
| `Provision` | Checkout, Terraform | Plans and applies Azure changes |
| `Deploy` | Checkout, Terraform, Ansible, smoke tests | Releases the images named by `IMAGE_TAG` |

`IMAGE_TAG` is the build number of a successful CI run. The CI pipeline does not
start the CD pipeline. See the [Azure deployment guide](azure-deployment.md) for
setup, credentials and the first deployment.

## Finding a failure

| Failed stage | Check first |
| --- | --- |
| CI: Update source code | Local changes or diverged history in the lab clone |
| CI: Test | Application code and tests |
| CI: Build and start, Health checks | Dockerfiles, `.env` and container logs |
| CI: Push to Docker Hub | The `dockerhub-creds` credential |
| CD: Checkout | Missing or invalid build parameters |
| CD: Terraform | Azure credentials, permissions and state storage |
| CD: Ansible deploy | SSH access, the VM, `azure-app-env` and image tags |
| CD: HTTPS smoke tests | DNS name, Caddy certificate and backend health |
