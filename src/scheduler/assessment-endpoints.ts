import { assessmentEndpoint, scenarios } from "@/pongo/monitors/assessment";

export function startAssessmentEndpoints() {
  // Hono replaces the global Response when the scheduler API starts.
  const NativeResponse = Response;
  const address = new URL(assessmentEndpoint);
  return Bun.serve({
    hostname: address.hostname,
    port: Number(address.port),
    async fetch(request) {
      const id = new URL(request.url).pathname.slice(1);
      if (!Object.hasOwn(scenarios, id)) {
        return new NativeResponse(null, { status: 404 });
      }
      const { name, code, delay } = scenarios[id as keyof typeof scenarios];
      await Bun.sleep(delay);
      return NativeResponse.json(
        { name, scenario: "controlled demo" },
        {
          status: code,
        },
      );
    },
  });
}
