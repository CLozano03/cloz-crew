# Docker

Image with `bootstrap.sh` already run, plus herdr, jq, git, python3 and Node. No systemd, so jevos is skipped.

## Build (from the repo root)
    docker build -t cloz-crew .
If herdr's installer moved: `--build-arg HERDR_URL=<url>`.

## Run
    docker run -d --name cloz -v "$PWD":/work -v cloz-home:/root/.local/state/cloz \
      -p 127.0.0.1:7777:7777 cloz-crew sleep infinity
    docker exec -it cloz herdr

- `-p 127.0.0.1:7777:7777` publishes cloz-web on the host loopback only (never use `-p 7777:7777`: that exposes it on every interface). The server inside listens on 0.0.0.0 (`CLOZ_WEB_HOST`), which is safe only because of that publish rule.
- Volumes: `/work` is your repo (bind mount), `/root/.local/state/cloz` is `$CLOZ_HOME` (named volume, survives `docker rm`).
- Re-enter any time with `docker exec -it cloz herdr` (or `bash`). Run the agents inside herdr, from `/work`.
- Credentials (claude auth, Jira) are not in the image: configure them inside the container, or move state with `cloz-export` / `cloz-import`.
