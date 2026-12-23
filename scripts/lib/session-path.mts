// session-path.mts <id>: the pi session file of this run of the worker (usage-log.sh), or nothing.
import { findWorkerSession } from "./session.mts";

const session = findWorkerSession(process.argv[2]);
if (session?.own && !session.stale) console.log(session.path);
