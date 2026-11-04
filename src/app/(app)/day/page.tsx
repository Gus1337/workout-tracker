import { Suspense } from "react";
import { DayEditor } from "./day-editor";

export default function DayPage() {
  return (
    <Suspense>
      <DayEditor />
    </Suspense>
  );
}
