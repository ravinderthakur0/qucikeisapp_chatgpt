import { bindings, defineConfig } from "cf/config";
import * as entrypoint from "./worker.mjs" with { type: "cf-worker" };

export default defineConfig({
  worker: {
    name: "quickies-audio-api",
    entrypoint,
    compatibilityDate: "2026-12-18",
    domains: [process.env.QUICKIES_AUDIO_API_HOST || "terminal.quickies.online"],
    env: {
      DB: bindings.d1({ name: "quickies-audio" }),
      SEARCH_LIMIT: bindings.rateLimit({ namespace: "120308", simple: { limit: 30, period: 60 } }),
    },
    observability: {
      enabled: true,
      headSamplingRate: 0.01,
      traces: { enabled: true, headSamplingRate: 0.01 },
    },
  },
});
