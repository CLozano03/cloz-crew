import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
const api = "http://127.0.0.1:8780";
// dev: `npm run dev` proxies the API; prod: backend serves dist/ itself
export default defineConfig({ plugins: [react()], server: { proxy: Object.fromEntries(["workers", "tasks", "events", "overview", "stream"].map((p) => ["/" + p, api])) } });
