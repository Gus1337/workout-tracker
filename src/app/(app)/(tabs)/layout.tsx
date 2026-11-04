import { TabBar } from "@/components/tab-bar";

export default function TabsLayout({ children }: { children: React.ReactNode }) {
  return (
    <>
      <div className="pb-[calc(5rem+env(safe-area-inset-bottom))]">{children}</div>
      <TabBar />
    </>
  );
}
