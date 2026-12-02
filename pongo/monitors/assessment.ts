import { monitor } from "../../src/lib/config-types";

export const assessmentEnabled =
  process.env.PONGO_MONITOR_PROFILE === "assessment";

export const assessmentEndpoint = "http://127.0.0.1:3109";

export const scenarios = {
  "demo-healthy": { name: "Healthy API", code: 200, delay: 110 },
  "demo-catalog": { name: "Catalog API", code: 200, delay: 270 },
  "demo-session": { name: "Session API", code: 200, delay: 390 },
  "demo-search": { name: "Search API", code: 200, delay: 820 },
  "demo-slow": { name: "Slow API", code: 200, delay: 930 },
  "demo-reports": { name: "Reports API", code: 200, delay: 1250 },
  "demo-billing": { name: "Billing API", code: 502, delay: 150 },
  "demo-notifications": { name: "Notifications API", code: 500, delay: 160 },
  "demo-outage": { name: "Unavailable API", code: 503, delay: 180 },
};

export const assessmentMonitors = Object.fromEntries(
  Object.entries(scenarios).map(([id, scenario]) => [
    id,
    monitor({
      name: `Demo · ${scenario.name}`,
      interval: "20s",
      timeout: "5s",
      async handler() {
        const start = performance.now();
        const response = await fetch(`${assessmentEndpoint}/${id}`, {
          signal: AbortSignal.timeout(4000),
        });
        await response.text();
        const responseTime = Math.round(performance.now() - start);
        return {
          status: !response.ok
            ? "down"
            : responseTime >= 650
              ? "degraded"
              : "up",
          responseTime,
          statusCode: response.status,
        };
      },
    }),
  ]),
);
