# Docker and servers

Image with `bootstrap.sh` already run, plus herdr, jq, git, python3 and Node. No systemd, so jevos is skipped. `cloz-panel` (the dashboard) does not work inside: it needs its own Postgres container. Use `cloz-web`.

## Build (from the repo root)
    docker build -t cloz-crew .
If herdr's installer moved: `--build-arg HERDR_URL=<url>`.

## Run (from the repo you want to work on)
    docker run -d --init --name cloz -v "$PWD":/work \
      -v cloz-home:/root/.local/state/cloz -v cloz-pi:/root/.pi/agent \
      -p 127.0.0.1:8787:8787 cloz-crew sleep infinity
    docker exec -it cloz herdr

First time, inside herdr: run `clozpi`, then `/login`; set `git config --global user.name` and `user.email`.

- **Volumes.** `/work` is your repo (files created there belong to root). `cloz-home` is `$CLOZ_HOME`. `cloz-pi` holds clozpi's login, settings and sessions. All three survive `docker rm`; anything else, such as `~/.gitconfig` and SSH keys, does not.
- **Board.** `docker exec -d cloz cloz-web`, then http://127.0.0.1:8787.
- **Port.** Keep `127.0.0.1:` in `-p`: cloz-web has no login, and `-p 8787:8787` would show it to the whole network.

## On a server
Nothing is exposed; everything goes through SSH.

    ssh -t server docker exec -it cloz herdr      # work
    ssh -N -L 8787:127.0.0.1:8787 server          # board on your own http://127.0.0.1:8787

Closing the terminal does not stop the container.

## Upgrade
Rebuild the image, `docker rm -f cloz`, run it again, then `docker exec cloz /opt/cloz-crew/bootstrap.sh`: the `cloz-pi` volume keeps the old packages until then.

## Bring your state from another machine
    cloz-export state.tar                                                  # old machine
    docker cp state.tar cloz:/tmp/ && docker exec cloz cloz-import /tmp/state.tar /old/path/repo=/work
    docker exec cloz /opt/cloz-crew/bootstrap.sh                           # installs the packages your settings name

Credentials are never exported: log in again.
