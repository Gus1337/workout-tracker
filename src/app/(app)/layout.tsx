import { AppRuntime } from "@/components/app-runtime";

export default function AppLayout({ children }: { children: React.ReactNode }) {
  return (
    <>
      <AppRuntime />
      {children}
    </>
  );
}
