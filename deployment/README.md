# UVMS - Continuous Deployment (Jenkins + Terraform + Azure)

Push to GitHub -> Jenkins runs `deployment/Jenkinsfile` -> Terraform creates or
updates the Azure VM -> the app is built and started with Docker Compose on that
VM -> the pipeline checks the frontend, the API and the database.

The repository's root `Jenkinsfile` (CI) and `docker-compose.yml` are untouched.

## Architecture (derived from the source code)

| Component | Details |
|---|---|
| Frontend | React/Vite, served by nginx on container port 80. Calls the API with the relative URL `/api`, so it needs no URL setting. |
| Backend | Node 20 + Express on port 5000, reached only through nginx (`/api/` is proxied to `backend:5000`). |
| Database | MongoDB 7 with authentication, in a named volume. Never published on the host. |
| Azure | Resource group (bootstrap) -> VNet, subnet, NSG, static public IP, NIC, Ubuntu 24.04 VM (Terraform). |
| Open ports | 8080 from anywhere; 22 only from the Jenkins agent's public IP (/32). |

Environment variables the application reads (from the source): `MONGO_URI`,
`JWT_SECRET`, `JWT_EXPIRES_IN`, `PORT`, `CLIENT_URL`, `NODE_ENV`.
`MONGO_URI` credentials and `JWT_SECRET` are generated **on the VM** the first
time (`~/uvms/.env`, mode 600) and never pass through GitHub, Terraform or Jenkins.

## Files

```
deployment/
  Jenkinsfile                       CD pipeline (Jenkins job: script path deployment/Jenkinsfile)
  docker/docker-compose.prod.yml    production stack (host port 8080, DB auth, health checks)
  scripts/
    azure-bootstrap.sh              ONE-TIME, local machine: state storage, service principal, Jenkins credentials
    deploy.sh                       Jenkins agent: pack + upload release, start it over SSH
    configure-vm.sh                 on the VM: .env secrets, docker compose up, optional seed
    health-check.sh                 Jenkins agent: frontend / API / database checks
  terraform/                        versions, providers, main, security (NSG), variables, outputs,
                                    cloud-init.sh.tftpl, terraform.tfvars.example
```

## Where each command runs

| Where | What |
|---|---|
| Your local Ubuntu machine | Install tools, `az login`, run `azure-bootstrap.sh` (once, and for rotate/revoke). |
| Jenkins controller/agent | Needs Java, Jenkins, Git, Terraform, ssh client, curl. It does not need Docker or Azure CLI for this pipeline. |
| Azure VM | Nothing manual. Terraform's cloud-init installs Docker; `configure-vm.sh` is run by the pipeline. |
| Jenkins pipeline | Terraform init/validate/plan/apply, upload, deploy, health check. |

## 1. Install the tools (Ubuntu, local machine = Jenkins machine)

Check first: `java -version; git --version; terraform version; az version; ssh -V`

```bash
sudo apt-get update
sudo apt-get install -y git curl openssh-client python3 gnupg software-properties-common fontconfig openjdk-17-jre

# Terraform (HashiCorp apt repository)
wget -O- https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt-get update && sudo apt-get install -y terraform

# Azure CLI
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash

# Jenkins: follow https://www.jenkins.io/doc/book/installing/linux/ (Debian/Ubuntu section);
# the repository key changes from time to time, so copy the current commands from that page.
```

Jenkins plugins (Manage Jenkins -> Plugins): Pipeline, Git, Credentials,
Plain Credentials, SSH Credentials. The agent running the job must have `terraform` on its PATH.

## 2. One-time Azure bootstrap (manual, local machine)

Jenkins cannot create its own first Azure credential, so you authenticate once as yourself:

```bash
az login                         # an Owner of your Azure for Students subscription
az account show                  # confirm the right subscription
# Pick a region your subscription allows and that offers your VM size:
az vm list-skus --location centralindia --size Standard_B --output table
```

Create a Jenkins API token (Jenkins -> your user -> Security -> Add new Token), then:

```bash
export JENKINS_URL=http://localhost:8080
export JENKINS_USER=<your jenkins user>
export JENKINS_API_TOKEN=<token>
cd deployment/scripts
./azure-bootstrap.sh --location centralindia      # use your region
```

This is idempotent and creates:
the resource groups `uvms-rg` and `uvms-tfstate-rg`, a private versioned storage
account for Terraform state, one service principal (`uvms-jenkins-terraform`) with
**Contributor on `uvms-rg` only** and **Storage Blob Data Contributor on the state
account only**, an SSH key `~/.ssh/uvms_azure_ed25519`, and these Jenkins credentials:

| ID | Type | Content |
|---|---|---|
| `azure-service-principal` | Username with password | appId / secret (expires after 1 year) |
| `azure-tenant-id` | Secret text | tenant id |
| `azure-subscription-id` | Secret text | subscription id |
| `uvms-tfstate-storage-account` | Secret text | state storage account name |
| `uvms-azure-ssh-key` | SSH username with private key | user `azureuser` + private key |

Existing credentials are reused, never duplicated. Without the three `JENKINS_*`
variables the script skips Jenkins, saves the secret to `~/.uvms-azure/sp-secret.txt`
(mode 600) and you create the credentials above by hand, then delete that file.

Authentication model: bootstrap = your own interactive `az login` (one time);
credential provisioning = this script; normal deployments = the service principal.
Managed identity and OIDC are not usable with a local Jenkins (no Azure identity,
no public issuer URL), so a scoped service principal with an expiring secret is
the safest practical option. If your tenant blocks `az ad sp create-for-rbac`, see Troubleshooting.

## 3. Create the Jenkins job

New Item -> Pipeline -> *Pipeline script from SCM* -> Git -> your GitHub repo URL
and branch (use `*/main` or the branch you deploy) -> Script Path
`deployment/Jenkinsfile`. The pipeline polls GitHub every ~5 minutes; use a GitHub
webhook instead if Jenkins is reachable from the internet. The first run applies
default parameters; later runs use *Build with Parameters*.

Parameters: `ACTION` (deploy / infra-only / plan-only / destroy),
`AZURE_RESOURCE_GROUP_NAME`, `VM_SIZE`, `SSH_ALLOWED_CIDR` (empty = auto-detect the
agent's public IP), `SEED_DATABASE`.

## 4. Deploy

Run the job (ACTION = `deploy`). Stages: Checkout, Verify Tools, Terraform Init
(remote state), Validate, Plan, approval gate (only if resources would be destroyed
or replaced), Apply (only if there are changes), Read Outputs, Deploy Application,
Health Check. Terraform state is remote, so re-running never creates duplicate
infrastructure; a code-only push produces "no changes" and just redeploys the app.

**First deployment has no users.** Re-run once with `SEED_DATABASE` ticked (venues,
time slots and demo accounts such as `admin@uvms.local`), then change those passwords
immediately - the defaults are public in the repository.

## 5. Verification

```bash
# Pipeline already ran deployment/scripts/health-check.sh. Repeat by hand:
IP=<public_ip from the job log>
curl -i http://$IP:8080/                                                          # 200, React app
curl -i -X POST -H 'Content-Type: application/json' -d '{}' http://$IP:8080/api/auth/login   # 400 -> API reachable
curl -i -X POST -H 'Content-Type: application/json' \
  -d '{"email":"x@invalid.local","password":"nope"}' http://$IP:8080/api/auth/login          # 401 -> MongoDB queried
nc -vz -w 3 $IP 27017; nc -vz -w 3 $IP 5000                                  # must FAIL (not exposed)
```

Redeploy check: run the job again without code changes. The plan must show
"No changes" and Terraform Apply is skipped.

Terraform by hand (optional): `cd deployment/terraform`, set the `ARM_*` service
principal environment variables and `TF_STATE_STORAGE_ACCOUNT`, then initialize the
remote backend with the same settings as Jenkins:

```bash
terraform init \
  -backend-config="resource_group_name=uvms-tfstate-rg" \
  -backend-config="storage_account_name=$TF_STATE_STORAGE_ACCOUNT" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=uvms.tfstate" \
  -backend-config="use_azuread_auth=true"
terraform validate
```

## 6. Credential rotation and revocation

```bash
./azure-bootstrap.sh --rotate    # new secret, old one invalidated, Jenkins credential updated
./azure-bootstrap.sh --revoke    # deletes the service principal; then delete the Jenkins credential
```
Rotate before the 1-year expiry. Rotate the SSH key by deleting `~/.ssh/uvms_azure_ed25519`
and the Jenkins credential `uvms-azure-ssh-key`, re-running the bootstrap, and running the
pipeline with a VM replacement (the key is installed at VM creation).

## 7. Cleanup

Run the job with `ACTION=destroy` (asks for approval; deletes the VM, network and IP, and the
MongoDB data on the VM). The resource groups and the state storage remain. To remove
everything: `az group delete -n uvms-rg` and `az group delete -n uvms-tfstate-rg`, then
`./azure-bootstrap.sh --revoke`.

## 8. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `credentials 'azure-...' not found` | Run the bootstrap with the Jenkins variables or create the credentials from the table in section 2. |
| Bootstrap: service principal creation fails | Student tenants may block app registrations. Ask your tenant admin, or use another tenant; or run Terraform locally with `az login` (not automated). |
| `SkuNotAvailable` / `RequestDisallowedByPolicy` | Region or size is blocked for your subscription. Re-run `az vm list-skus`, create the group in an allowed region (bootstrap `--location`), change `VM_SIZE`. |
| `AuthorizationFailed` in plan/apply | The service principal needs Contributor on `uvms-rg` (re-run the bootstrap). |
| Backend config / 403 on state | Storage Blob Data Contributor role can take a few minutes to propagate. Re-run. |
| `Could not detect public IP` | Set `SSH_ALLOWED_CIDR` to the agent's `x.x.x.x/32`. |
| SSH timeout in Deploy | The agent's public IP changed since the NSG was set; re-run (the plan updates the rule). Agents behind a rotating NAT need a fixed egress IP. |
| `cloud-init` / Docker not ready | The script waits; if it still fails, SSH in and run `sudo tail -n 50 /var/log/cloud-init-output.log`. |
| Stack unhealthy | The pipeline prints container status and masked logs. On the VM: `sudo docker compose -p uvms -f ~/uvms/src/deployment/docker/docker-compose.prod.yml --env-file ~/uvms/.env ps`. |
| "MongoDB volume without authentication already exists" | A volume from an older no-auth deployment is on the VM. If the data can be discarded: `sudo docker compose -p uvms down -v`, re-run. |
| Frontend build killed / out of memory | The VM has 2 GB swap from cloud-init; use a larger `VM_SIZE` if it persists. |
| `terraform fmt` unstable build | Cosmetic. Run `terraform fmt -recursive` in `deployment/terraform`. |

## 9. Known limitations and things to review

* The backend logs its full Mongo connection string at startup (`config/db.js`). The pipeline
  masks it in everything it prints, but `docker logs` on the VM shows the password. Application code was not changed.
* `agent.jar` (Jenkins agent binary) is committed in the repository root. Remove it from Git
  (`git rm --cached agent.jar`); it is excluded from the VM upload either way.
* There is no automatic rollback: a failed deployment leaves the new containers in place.
* HTTP only (no domain or TLS). Traffic and JWTs are unencrypted until you add HTTPS.
* The Terraform state storage account allows shared-key access (the default) so the bootstrap can create the container; Terraform itself authenticates with Azure AD.
* None of this was run against a real Azure subscription or Jenkins while writing it.
  Validate with the steps above and report any failing stage.
