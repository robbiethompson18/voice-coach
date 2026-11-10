import { defineConfig } from "vite";

export default defineConfig({
  // Caddy maps http://voice-coach.localhost/ to this port, so it must not drift.
  server: { host: "127.0.0.1", port: 7107, strictPort: true },
});
