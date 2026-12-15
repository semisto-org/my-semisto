import { useMemo, type ReactNode } from "react";
import { indexDesVisages, useVisages } from "../api/faces";
import { useMe } from "../api/me";
import { VisagesContext } from "../ui/Avatar";

// Gives every Avatar of the team app the photo of the person it names (v1
// `shared/_avatar`): screens that only know a name still show the face.
export function VisagesProvider({ children }: { children: ReactNode }) {
  const me = useMe();
  const visages = useVisages(me.data?.current_hub?.id);
  const trouver = useMemo(() => {
    const index = indexDesVisages(visages.data ?? []);
    return (nom: string) => index.get(nom.trim().toLocaleLowerCase("fr")) ?? undefined;
  }, [visages.data]);
  return <VisagesContext.Provider value={trouver}>{children}</VisagesContext.Provider>;
}
