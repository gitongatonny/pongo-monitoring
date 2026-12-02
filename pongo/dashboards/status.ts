import type { DashboardConfig } from "@/lib/config-types";
import { assessmentEnabled, assessmentMonitors } from "../monitors/assessment";

export default {
  name: assessmentEnabled ? "Assessment Demo Status" : "Status",
  slug: "status",
  public: true,
  monitors: assessmentEnabled
    ? Object.keys(assessmentMonitors)
    : ["vercel", "hackernews", "wikipedia"],
  slaTarget: 99.9,
} satisfies DashboardConfig;
