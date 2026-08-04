# salt-minion apt mirror

Published (by `.github/workflows/salt-mirror.yml`) to the `gh-pages` branch at
`https://non7top.github.io/packages/salt/ubuntu/`.

Serves a partial, verbatim mirror of Salt's official apt repo
(`https://packages.broadcom.com/artifactory/saltproject-deb/`, `stable main`):

- `dists/stable/` is copied byte-for-byte from upstream, including the
  original signed `Release`/`InRelease`/`Release.gpg` - the signature is
  still verifiable with Salt's own `salt-archive-keyring`, no new GPG key
  needed.
- `pool/` only contains the `.deb` for the *current latest* version of
  `salt-minion` and `salt-common` (its exact-version dependency), not the
  full upstream history. apt always resolves installs to the newest
  available version, so nothing else in the index is ever requested.

Point `/etc/apt/sources.list.d/salt.list` at this URL instead of
`packages.broadcom.com` to install `salt-minion` without depending on
Broadcom's repo being reachable:

```
deb [signed-by=/etc/apt/keyrings/salt-archive-keyring-2023.pgp arch=amd64] https://non7top.github.io/packages/salt/ubuntu/ stable main
```

The workflow runs yearly (`0 0 1 1 *`) plus on manual dispatch, and is a
no-op if the upstream version hasn't changed since the last run.
