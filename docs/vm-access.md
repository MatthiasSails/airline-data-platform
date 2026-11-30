# VM access

The production VM: AWS Lightsail, `eu-central-1`, Ubuntu, user `ubuntu`. Host name and account
are in Proton Pass (vault "Airlines"); ask the project owner.

---

## SSH

The team uses the shared key `airline_team` (Ed25519, OpenSSH format, not `.pem`). It can be
revoked on its own by removing its line from `authorized_keys`. Ask for the private key as a
file; copy and paste corrupts it.

```bash
chmod 400 ~/.ssh/airline_team          # macOS / Linux
# Windows (PowerShell): icacls $env:USERPROFILE\.ssh\airline_team /inheritance:r /grant:r "$env:USERNAME:R"

ssh -i ~/.ssh/airline_team ubuntu@<VM_HOST>   # <VM_HOST> from Proton Pass
```

---

## What runs there

The Portainer stacks listed in [deployment/README.md](../deployment/README.md): ETL, dashboards,
API, ML service and landing page, exposed through a Cloudflare Tunnel.
