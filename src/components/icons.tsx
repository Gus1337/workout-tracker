// Minimal stroke icons (24px grid, currentColor).
const base = { width: 24, height: 24, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", strokeWidth: 1.8, strokeLinecap: "round", strokeLinejoin: "round" } as const;

export const ClockIcon = () => (<svg {...base} aria-hidden><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3 2" /></svg>);
export const CalendarIcon = () => (<svg {...base} aria-hidden><rect x="3.5" y="5" width="17" height="15" rx="2.5" /><path d="M3.5 10h17M8 3v4M16 3v4" /></svg>);
export const ChartIcon = () => (<svg {...base} aria-hidden><path d="M6 20V11M12 20V5M18 20v-7" /></svg>);
export const GearIcon = () => (<svg {...base} aria-hidden><circle cx="12" cy="12" r="3" /><path d="M12 2.5v3M12 18.5v3M2.5 12h3M18.5 12h3M5.3 5.3l2.1 2.1M16.6 16.6l2.1 2.1M5.3 18.7l2.1-2.1M16.6 7.4l2.1-2.1" /></svg>);
export const BackIcon = () => (<svg {...base} aria-hidden><path d="M15 5l-7 7 7 7" /></svg>);
export const ChevronIcon = () => (<svg {...base} width={18} height={18} aria-hidden><path d="M9 5l7 7-7 7" /></svg>);
