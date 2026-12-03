# Deploy Vault Siege to Azure

The Docker Hub job builds and publishes the frontend and backend. The Azure
job provisions one Ubuntu VM and deploys a pair of images by build number.
Caddy serves HTTPS on the Azure-assigned DNS name. PostgreSQL runs on the VM
with a persistent Docker volume. The frontend proxies `/api/` to the backend
on the Compose network.

## Set up Azure and Jenkins

1. Create an application resource group and a private Blob container for
   Terraform state. Enable blob versioning for state recovery. Register
   `Microsoft.Network` and `Microsoft.Compute` in the application subscription.
   Give the Jenkins Entra service principal **Contributor** on the application
   resource group and **Storage Blob Data Contributor** on the state container.
   Jenkins needs network access to the storage endpoint. Use one state
   container per environment because the blob key is `vault-siege.tfstate`.
2. Label a trusted Linux Jenkins agent `azure-deploy`. Install Terraform 1.6
   or newer in the 1.x series, Git, OpenSSH and curl 7.71 or newer. Install
   Ansible with `uv tool install 'ansible-core>=2.17,<3'` and make
   `ansible-playbook` available on the Jenkins agent's PATH.
3. Create or update a Jenkins **Pipeline** job using **Pipeline script from SCM**.
   Use this repository's trusted deployment branch and set the script path to
   `jenkins/Jenkinsfile.azure`. Run the job once if Jenkins needs to populate
   its build parameters.
4. Add the credentials below to the job's scope. Keep the SSH private key
   dedicated to this deploy job and use a passphrase-free RSA key for
   unattended access. Add the known-hosts file after provisioning.

| Jenkins credential ID | Type | Value |
| --- | --- | --- |
| `azure-terraform` | Username with password | Entra application client ID and client secret |
| `azure-vm-ssh` | SSH Username with private key | `azureuser` and the deployment SSH private key |
| `azure-vm-known-hosts` | Secret file | A verified OpenSSH known-hosts entry for the VM public IP |
| `azure-app-env` | Secret file | The three application secrets below, in Compose dotenv format |
| `dockerhub-creds` | Username with password | Existing Docker Hub account and token used by the image-publishing job |

Example `azure-app-env` format. Replace all three values before uploading.
Use a random URL-safe PostgreSQL password, such as the output of
`openssl rand -hex 32`, and an independent random JWT secret. Keep the same
database password on redeploys because PostgreSQL reads it when the volume is
first initialized. The admin password applies when the first admin is seeded.
Use single quotes in the dotenv file to keep dollar signs literal.

```dotenv
POSTGRES_PASSWORD='replace-with-a-random-hex-value'
JWT_SECRET='replace-with-an-independent-random-secret'
ADMIN_PASSWORD='replace-with-a-strong-admin-password'
```

## First deployment

1. Run the existing Docker Hub job from a checkout that includes the same-origin
   API change. Record its successful build number. Earlier frontend images
   built against localhost require a new build for Azure.
2. Run the Azure job with **Plan**. Set the tenant and subscription IDs,
   state account and container, application resource group, DNS label and
   Jenkins SSH CIDR. The VM uses the resource group's region and the
   `Standard_B2s` SKU. Choose an available DNS label and use the Jenkins
   agent's public egress IP with `/32` for SSH when it has a fixed address.
3. Review the plan and run **Provision** with the same settings. Jenkins
   creates and applies a new plan and prints the VM public IP and DNS name.
4. Retrieve the VM's public SSH host key through Azure's authenticated control
   plane. In Azure Portal, open **Virtual machines → vault-siege → Run command
   → RunShellScript** and run `cat /etc/ssh/ssh_host_ed25519_key.pub`.
   Save the first two fields of the resulting key with the public IP prefixed,
   as in `PUBLIC_IP ssh-ed25519 BASE64_KEY`, and upload that single line as
   `azure-vm-known-hosts`. Jenkins checks this key before sending secrets.
5. Run **Deploy** with the same Azure subscription, tenant and state settings.
   Set `IMAGE_TAG` to the recorded Docker Hub build number. Jenkins checks
   both the public HTTPS frontend and the database-backed `/api/health` route
   and prints the site URL. The admin interface is at `/admin`.

For subsequent releases, run the Docker Hub job and then **Deploy** with the
new build number. To roll back application images, select an earlier compatible
build number. This preserves the database and leaves any schema changes in place.
The Terraform configuration protects the VM from accidental replacement in
Terraform. Back up PostgreSQL separately before relying on this single VM for
live data. A fresh database includes a sample hunt and a demonstration team code.

References for [Azure Blob state authentication](https://developer.hashicorp.com/terraform/language/backend/azurerm),
[Azure SSH host key verification](https://learn.microsoft.com/en-us/azure/virtual-machines/linux-vm-connect)
and [Caddy automatic HTTPS](https://caddyserver.com/docs/automatic-https).
