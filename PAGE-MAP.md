# Pongo page and source map

**For the live edit**, open [`src/app/page.tsx`](src/app/page.tsx). Change `metadata.title` for the browser tab and the `title` prop on `<PageHeading>` for the visible homepage heading. Sign in at `/login` before opening `/` on the assessment deployment. [Live demo commands](LIVE-DEMO.md)

## Operator pages and sign-in

| Page | URL | Source |
| --- | --- | --- |
| Overview | `/` | [`src/app/page.tsx`](src/app/page.tsx) |
| Sign-in | `/login` | [`src/app/login/page.tsx`](src/app/login/page.tsx) |
| Monitors | `/monitors` | [`src/app/monitors/page.tsx`](src/app/monitors/page.tsx) |
| Monitor details | `/monitors/vercel` | [`src/app/monitors/[id]/page.tsx`](src/app/monitors/%5Bid%5D/page.tsx) |
| Dashboards | `/dashboards` | [`src/app/dashboards/page.tsx`](src/app/dashboards/page.tsx) |
| Dashboard details | `/dashboards/<id>` | [`src/app/dashboards/[id]/page.tsx`](src/app/dashboards/%5Bid%5D/page.tsx) |
| Dashboard incident history | `/dashboards/<id>/incidents` | [`src/app/dashboards/[id]/incidents/page.tsx`](src/app/dashboards/%5Bid%5D/incidents/page.tsx) |
| Dashboard updates | `/dashboards/<id>/announcements` | [`src/app/dashboards/[id]/announcements/page.tsx`](src/app/dashboards/%5Bid%5D/announcements/page.tsx) |
| Alerts | `/alerts` | [`src/app/alerts/page.tsx`](src/app/alerts/page.tsx) |
| Settings | `/settings` | [`src/app/settings/page.tsx`](src/app/settings/page.tsx) |
| Notifications | `/settings/notifications` | [`src/app/settings/notifications/page.tsx`](src/app/settings/notifications/page.tsx) |

The `[id]` folders match dynamic URLs. Open a dashboard from `/dashboards` to see the actual ID. When an access code is configured, signed-out visitors at `/` are redirected to the public dashboard if exactly one is published. They see a dashboard list if there are multiple options.

## Public dashboard pages

The bundled public dashboard uses the slug `status` from [`pongo/dashboards/status.ts`](pongo/dashboards/status.ts).

| Tab | URL | Source |
| --- | --- | --- |
| Status | `/shared/status` | [`src/app/shared/[slug]/page.tsx`](src/app/shared/%5Bslug%5D/page.tsx) |
| Incidents | `/shared/status/incidents` | [`src/app/shared/[slug]/incidents/page.tsx`](src/app/shared/%5Bslug%5D/incidents/page.tsx) |
| Maintenance | `/shared/status/maintenance` | [`src/app/shared/[slug]/maintenance/page.tsx`](src/app/shared/%5Bslug%5D/maintenance/page.tsx) |
| Updates | `/shared/status/announcements` | [`src/app/shared/[slug]/announcements/page.tsx`](src/app/shared/%5Bslug%5D/announcements/page.tsx) |
| How it works | `/shared/status/how-it-works` | [`src/app/shared/[slug]/how-it-works/page.tsx`](src/app/shared/%5Bslug%5D/how-it-works/page.tsx) |

**How it works** renders the repo README when enabled. It defaults to visible in development. Set `SHOW_HOW_IT_WORKS=true` to enable it in a deployed environment. The operator menu’s **Documentation** link opens the upstream README on GitHub.

## Shared code and demo endpoints

| What to find | Source |
| --- | --- |
| Sidebar and public tab labels | [`src/components/app-shell.tsx`](src/components/app-shell.tsx) |
| Global layout and browser-title template | [`src/app/layout.tsx`](src/app/layout.tsx) |
| Sign-in page metadata | [`src/app/login/layout.tsx`](src/app/login/layout.tsx) |
| Main heading component | [`src/components/page-layout.tsx`](src/components/page-layout.tsx) |
| `/health`, `/ready`, `/version` | [`health/route.ts`](src/app/health/route.ts), [`ready/route.ts`](src/app/ready/route.ts), [`version/route.ts`](src/app/version/route.ts) |
| `/api/status.json` | [`src/app/api/status.json/route.ts`](src/app/api/status.json/route.ts) |
| `/shared/status/status.json` | [`src/app/shared/[slug]/status.json/route.ts`](src/app/shared/%5Bslug%5D/status.json/route.ts) |
| `/shared/status/availability.json` | [`src/app/shared/[slug]/availability.json/route.ts`](src/app/shared/%5Bslug%5D/availability.json/route.ts) |
