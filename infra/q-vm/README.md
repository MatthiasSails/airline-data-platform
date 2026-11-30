# infra/q-vm

Terraform for the Q VM (`aws-airline-q-1`), the pre-merge test environment. **Destroyed on
2026-11-20.** `terraform apply` builds a new VM with a new IP; the Portainer agent, the Portainer
endpoint and the auto-update of the Q stacks then have to be set up again by hand. While Q is
gone, `deploy-q` and `q-reset` skip with a notice.

| File | Purpose |
|---|---|
| `main.tf` | Lightsail instance, static IP, firewall rules |
| `variables.tf` | inputs; all have defaults except `prod_vm_ip` |
| `outputs.tf` | public IP and SSH user, for `~/.ssh/config` and the Portainer endpoint |
| `versions.tf` | provider pin and AWS region |
| `user_data.sh` | first-boot script: installs Docker, nothing else |
| `terraform.tfvars`, `terraform.tfstate*` | real values and state, gitignored |

Run with `AWS_PROFILE=terraform`.

## Three layers

1. **VM (this directory, Terraform):** instance, static IP, firewall. Ends once Docker is installed.
2. **Portainer agent (by hand over SSH):** registers the VM as a Portainer endpoint. It needs
   `AGENT_SECRET`, and `user_data` is readable through the instance metadata service, so the
   agent cannot start from `user_data.sh`.
3. **Applications and tunnel (Portainer stacks):** compose files in [deployment/](../../deployment/),
   pulled from git by Portainer like on the production VM.
