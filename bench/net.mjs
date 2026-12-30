// The box has no network of its own. `serve <socket> <host>...` (outside): CONNECT proxy to those hosts, port 443 only.
// `run <socket> <cmd>...` (inside): 127.0.0.1:3128 goes to that socket, and cmd runs with it as its HTTPS proxy.
import net from "node:net";
import { spawn } from "node:child_process";

const [mode, sock, ...rest] = process.argv.slice(2);
const join = (a, b) => { a.pipe(b).pipe(a); a.on("error", () => b.destroy()); b.on("error", () => a.destroy()); };
if (mode === "serve") {
  net.createServer((c) => { c.on("error", () => {}); c.once("data", (d) => {
    const [method, target] = d.toString().split(" ");
    const ok = method === "CONNECT" && rest.some((h) => target === `${h}:443`);
    console.log(new Date().toISOString(), method, target, ok ? "allowed" : "refused");
    if (!ok) return c.end("HTTP/1.1 403 Forbidden\r\n\r\n");
    const s = net.connect(443, target.slice(0, -4), () => { c.write("HTTP/1.1 200 OK\r\n\r\n"); join(c, s); });
    s.on("error", () => c.destroy());
  }); }).listen(sock);
} else {
  net.createServer((c) => join(c, net.connect(sock))).listen(3128, "127.0.0.1", function () {
    const proxy = "http://127.0.0.1:3128";
    spawn(rest[0], rest.slice(1), { stdio: "inherit", env: { ...process.env, HTTPS_PROXY: proxy, HTTP_PROXY: proxy, NO_PROXY: "localhost,127.0.0.1", NODE_USE_ENV_PROXY: "1" } })
      .on("exit", (code, signal) => process.exit(signal ? 1 : code));
  });
}
