import { Suspense } from "react";
import { Stats } from "./stats";

export default function StatsPage() {
  // Stats reads ?range= from the URL, which needs a Suspense boundary when prerendering.
  return (
    <Suspense>
      <Stats />
    </Suspense>
  );
}
