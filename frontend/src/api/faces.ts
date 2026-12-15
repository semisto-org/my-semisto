import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// The faces of a hub (GET /people/faces): every member, avatar_url null without a photo.
// Read once per hub; every Avatar drawn from a name looks its photo up here.
export type Visage = { id: number; name: string; display_name: string; avatar_url: string | null };

export const facesKey = (hubId: number) => ["people-faces", hubId] as const;

export function useVisages(hubId: number | null | undefined) {
  return useQuery<Visage[]>({
    queryKey: facesKey(hubId ?? 0),
    queryFn: ({ signal }) => api<{ faces: Visage[] }>("/people/faces", { signal, hubId }).then((r) => r.faces),
    enabled: !!hubId,
    staleTime: 5 * 60 * 1000,
  });
}

// Name → photo. Both the full name and the first name lead to the photo; a
// name two people share leads nowhere (initials rather than the wrong face),
// even when only one of them has a photo.
export function indexDesVisages(visages: Visage[]): Map<string, string | null> {
  const index = new Map<string, string | null>();
  const poser = (cle: string, url: string | null) => {
    const k = cle.trim().toLocaleLowerCase("fr");
    if (!k) return;
    index.set(k, index.has(k) && index.get(k) !== url ? null : url);
  };
  for (const v of visages) {
    poser(v.name, v.avatar_url);
    if (v.display_name !== v.name) poser(v.display_name, v.avatar_url);
  }
  return index;
}
