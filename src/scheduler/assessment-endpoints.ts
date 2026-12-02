import { assessmentEndpoint, scenarios } from "@/pongo/monitors/assessment";

export function startAssessmentEndpoints() {
  const address = new URL(assessmentEndpoint);
  return Bun.serve({
    hostname: address.hostname,
    port: Number(address.port),
    async fetch(request) {
      const id = new URL(request.url).pathname.slice(1);
      if (!Object.hasOwn(scenarios, id)) {
        return new Response(null, { status: 404 });
      }
      const { name, code, delay } = scenarios[id as keyof typeof scenarios];
      await Bun.sleep(delay);
      return Response.json(
        { name, scenario: "controlled demo" },
        {
          status: code,
        },
      );
    },
  });
}
