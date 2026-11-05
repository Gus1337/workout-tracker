"use client";

import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { parseRange, type Range } from "@/lib/selectors";

/**
 * The progress range lives in the URL (?range=lifetime), so Back returns to the view you
 * left and links can carry it between Stats and an exercise. Needs a Suspense boundary.
 */
export function useRange(): [Range, (r: Range) => void] {
  const params = useSearchParams();
  const pathname = usePathname();
  const router = useRouter();
  const set = (r: Range) => {
    const next = new URLSearchParams(params);
    if (r === "meso") next.delete("range");
    else next.set("range", r);
    const qs = next.toString();
    router.replace(qs ? `${pathname}?${qs}` : pathname, { scroll: false });
  };
  return [parseRange(params.get("range")), set];
}

/** Adds the range to a link, leaving the default (mesocycle) out of the URL. */
export const withRange = (href: string, range: Range) => (range === "meso" ? href : `${href}&range=${range}`);

const OPTIONS: { value: Range; label: string }[] = [
  { value: "meso", label: "Mesocycle" },
  { value: "lifetime", label: "Lifetime" },
];

export function RangeToggle({ value, onChange, className = "" }: { value: Range; onChange: (r: Range) => void; className?: string }) {
  return (
    <div role="radiogroup" aria-label="Progress range" className={`flex rounded-full bg-card p-1 ${className}`}
      onKeyDown={(e) => {
        // Arrow keys move between options, as in a native radio group.
        if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
          e.preventDefault();
          onChange(value === "meso" ? "lifetime" : "meso");
        }
      }}>
      {OPTIONS.map((o) => {
        const on = o.value === value;
        return (
          <button key={o.value} type="button" role="radio" aria-checked={on} tabIndex={on ? 0 : -1}
            onClick={() => onChange(o.value)}
            className={`h-10 flex-1 rounded-full text-sm font-medium transition-colors ${on ? "bg-prussian text-bg" : "text-dusk"}`}>
            {o.label}
          </button>
        );
      })}
    </div>
  );
}
