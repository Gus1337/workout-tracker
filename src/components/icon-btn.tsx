export function IconBtn({ label, onClick, disabled, children }: { label: string; onClick: () => void; disabled?: boolean; children: React.ReactNode }) {
  return (
    <button type="button" aria-label={label} disabled={disabled} onClick={onClick}
      className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl text-dusk disabled:opacity-30">
      {children}
    </button>
  );
}
