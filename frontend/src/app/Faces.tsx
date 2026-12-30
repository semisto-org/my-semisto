import { useMemo, type ReactNode } from "react";
import { faceIndex, useFaces } from "../api/faces";
import { useMe } from "../api/me";
import { FacesContext } from "../ui/Avatar";

// Gives every Avatar of the team app the photo of the person it names (v1
// `shared/_avatar`): screens that only know a name still show the face.
export function FacesProvider({ children }: { children: ReactNode }) {
  const me = useMe();
  const faces = useFaces(me.data?.current_hub?.id);
  const find = useMemo(() => {
    const index = faceIndex(faces.data ?? []);
    return (name: string) => index.get(name.trim().toLocaleLowerCase("fr")) ?? undefined;
  }, [faces.data]);
  return <FacesContext.Provider value={find}>{children}</FacesContext.Provider>;
}
