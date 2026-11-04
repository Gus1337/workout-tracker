import { Suspense } from "react";
import { Progress } from "./progress";

export default function ExercisePage() {
  return (
    <Suspense>
      <Progress />
    </Suspense>
  );
}
