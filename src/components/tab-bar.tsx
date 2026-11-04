"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { CalendarIcon, ChartIcon, ClockIcon } from "./icons";

const TABS = [
  { href: "/", label: "Today", Icon: ClockIcon },
  { href: "/plan", label: "Plan", Icon: CalendarIcon },
  { href: "/stats", label: "Stats", Icon: ChartIcon },
];

export function TabBar() {
  const path = usePathname();
  return (
    <nav className="fixed inset-x-0 bottom-0 z-10 border-t border-line bg-bg pb-[env(safe-area-inset-bottom)]">
      <div className="mx-auto flex max-w-md">
        {TABS.map(({ href, label, Icon }) => {
          const active = href === "/" ? path === "/" : path.startsWith(href);
          return (
            <Link key={href} href={href} aria-current={active ? "page" : undefined}
              className={`flex h-16 flex-1 flex-col items-center justify-center gap-1 text-xs ${active ? "font-semibold text-ink" : "text-dusk"}`}>
              <Icon />
              {label}
            </Link>
          );
        })}
      </div>
    </nav>
  );
}
