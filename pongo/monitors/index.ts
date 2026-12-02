import { assessmentEnabled, assessmentMonitors } from "./assessment";
import hackernews from "./hackernews";
import vercel from "./vercel";
import wikipedia from "./wikipedia";

export default assessmentEnabled
  ? assessmentMonitors
  : { vercel, hackernews, wikipedia };
