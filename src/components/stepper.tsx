"use client";

import { useState } from "react";

type Props = {
  /** null shows an empty field (nothing entered yet); − and + then start from 0. */
  value: number | null;
  step: number;
  onChange: (v: number) => void;
  decimals?: boolean;
  label: string;
  dim?: boolean;
};

const round = (n: number) => Math.round(n * 100) / 100;

/** − value + control. The value is also directly editable (tap to type). */
export function Stepper({ value, step, onChange, decimals = false, label, dim }: Props) {
  const [text, setText] = useState<string | null>(null); // non-null while typing

  const commit = () => {
    if (text === null) return;
    const n = text.trim() === "" ? NaN : Number(text.replace(",", "."));
    if (Number.isFinite(n) && n >= 0) onChange(decimals ? round(n) : Math.round(n));
    setText(null);
  };

  const btn = "flex h-14 w-11 shrink-0 items-center justify-center text-2xl text-dusk active:text-ink";
  return (
    <div className="flex h-14 min-w-0 items-center rounded-2xl bg-card">
      <button type="button" aria-label={`Decrease ${label}`} className={btn}
        onClick={() => onChange(Math.max(0, round((value ?? 0) - step)))}>
        −
      </button>
      <input
        aria-label={label}
        inputMode={decimals ? "decimal" : "numeric"}
        className={`min-w-0 flex-1 bg-transparent text-center font-mono text-xl outline-none ${dim ? "text-dusk" : "text-ink"}`}
        placeholder="–"
        value={text ?? (value === null ? "" : String(round(value)))}
        onFocus={(e) => { setText(value === null ? "" : String(round(value))); e.currentTarget.select(); }}
        onChange={(e) => setText(e.target.value)}
        onBlur={commit}
        onKeyDown={(e) => e.key === "Enter" && e.currentTarget.blur()}
      />
      <button type="button" aria-label={`Increase ${label}`} className={btn}
        onClick={() => onChange(round((value ?? 0) + step))}>
        +
      </button>
    </div>
  );
}
