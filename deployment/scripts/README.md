# Deployment scripts

## Runbook: question → command

Export `PORTAINER_URL` once per shell first (see `CLAUDE.local.md`; it is not in this
repository because the repository is public). The API token is read from the macOS
Keychain item `portainer_api_mk`, never passed on the command line.

```bash
export PORTAINER_URL=https://<portainer-host>
```

| Question | Command |
|---|---|
| Is the container actually running the code we merged? | `portainerctl.py endpoints --only 3` — compare the image id, not the Portainer status |
| Which stacks exist, on which endpoint, with which env keys? | `portainerctl.py stacks` |
| Which commit and compose file does one stack track? | `portainerctl.py stack 14` |
| Is an environment reachable at all? | `portainerctl.py endpoints`; `status=down` means the agent is unreachable |
| Why is bronze not writing? | `portainerctl.py logs etl_bronze --tail 60`, look for `Quota: N of 500 requests left` |
| Force a stack onto the current image, and see whether it landed | `portainerctl.py redeploy 14 --apply --watch etl_bronze` (dry run without `--apply`); reports new image, unchanged, failed or stuck |
| Did a deploy I did not start (the poller) land? | `portainerctl.py watch 14 etl_bronze` ; start it before the deploy, one that is already over shows as a timeout |
| Is a deploy stuck behind the lock? | `portainerctl.py stacks` shows `deploying` long after the fact; `watch` times out with "stale lock" |
| Change one env var and redeploy | `portainerctl.py redeploy 14 --set OPENSKY_ENABLED=false --apply` |
| Is the GitOps poller healthy? | `portainerctl.py logs portainer --tail 200 --grep "failed to"` |

Stack ids referenced above: `14` = `airline-etl-bronze`, `15` = `airline-etl-silver`.
`portainerctl.py stacks` prints the current list.

---

## Rules

- **Only the image id proves a deploy.** Portainer can report "Stack deployment successful" while
  the container keeps the old image, for example when its poll runs before CI has pushed the new
  `:latest`. `watch`, `endpoints` and `redeploy --watch` therefore print the image id.
- **HTTP 409 means a deployment lock.** Portainer runs deployments one after another; a stack
  still queued or a deployment that died holds the lock. Restarting the `portainer` container
  clears it; the managed containers keep running.
- **A redeploy is asynchronous** since Portainer 2.45: the API answers within a second and the
  deployment runs afterwards. `redeploy --watch` takes its snapshot before sending.
- **One broken clone stops GitOps for every stack.** If `logs portainer --grep "failed to"` shows
  `repository already exists`, move the stack's directory under
  `/var/lib/docker/volumes/portainer_data/_data/compose/<stack-id>/` aside and restart Portainer.
- **`git/redeploy` replaces the whole environment array.** `redeploy --set` reads the stack first
  and changes one entry; never send a hand-built list.

---

## set-q-image-tag.sh

Points the Q stacks at an image tag; called by `build-push.yml` (`deploy-q`) and `q-reset.yml`.
It loops over `PORTAINER_Q_STACK_IDS` and skips stacks without `IMAGE_TAG`. When the Q endpoint
is down it deploys nothing and ends with a notice, because a redeploy against an unreachable
endpoint blocks the deployment queue, production included, for about 90 s per stack.

---

## Upgrading the Portainer server

Portainer itself is not a stack: it runs from a hand-started `docker run` on the production VM,
and the `portainer_data` volume holds its entire state (stacks, environment variables,
endpoints, API keys). The managed containers keep running during an upgrade; only the Portainer
UI and API are away for about a minute.

1. **Read the release notes** of every version in between for breaking changes to the
   stack API; this tooling depends on `PUT /stacks/{id}/git/redeploy`. Confirm the exact
   image tag exists on Docker Hub.
2. **Pull the new image first** (no downtime): `docker pull portainer/portainer-ce:<version>`.
3. **Check nothing is mid-deploy:** `portainerctl.py stacks` must show no stack in
   `deploying`.
4. **Stop and back up.** The database is only consistent while Portainer is stopped:
   ```bash
   docker stop portainer
   sudo tar czf ~/portainer_data-<old>-<UTC>.tgz -C /var/lib/docker/volumes/portainer_data/_data .
   ```
   `chmod 600` the archive (it contains every stack's environment variables, passwords included) and
   check `portainer.db` is in it.
5. **Swap the container, keeping the old one for rollback:**
   ```bash
   docker rename portainer portainer-<old>
   docker update --restart=no portainer-<old>   # or a VM reboot starts both
   docker run -d --name portainer --restart=always -p 9443:9443 \
     -v portainer_data:/data -v /var/run/docker.sock:/var/run/docker.sock \
     -e AGENT_SECRET="$(docker inspect portainer-<old> --format '{{range .Config.Env}}{{println .}}{{end}}' | sed -n 's/^AGENT_SECRET=//p')" \
     portainer/portainer-ce:<version>
   ```
   Without `AGENT_SECRET` the server loses its agents (the Q endpoint).
6. **Verify:** the start log shows `migrating database from version …` and `db migrated
   to …`; `GET /api/system/status` reports the new version with the same `InstanceID`;
   `portainerctl.py endpoints` and `stacks` look as before; `portainerctl.py logs
   portainer --grep "failed to"` is empty.
7. **Roundtrip:** a merge that builds an image, then `redeploy 14 --apply --watch
   etl_bronze` must report a new image.

**Rollback** is not "start the old image again": the new version migrated the database
and the old binary will not read it. Restore the tarball into the volume, then start
`portainer-<old>`. Delete the old container, the tarball, the old image and
`/data/backups/portainer.db.bak` (Portainer's own pre-migration copy) once the new version
has run cleanly for a while.
