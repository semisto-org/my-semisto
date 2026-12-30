import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// The faces of a hub (GET /people/faces): every member, avatar_url null without a photo.
// Read once per hub; every Avatar drawn from a name looks its photo up here.
export type Face = { id: number; name: string; display_name: string; avatar_url: string | null };

export const facesKey = (hubId: number) => ["people-faces", hubId] as const;

export function useFaces(hubId: number | null | undefined) {
  return useQuery<Face[]>({
    queryKey: facesKey(hubId ?? 0),
    queryFn: ({ signal }) => api<{ faces: Face[] }>("/people/faces", { signal, hubId }).then((r) => r.faces),
    enabled: !!hubId,
    staleTime: 5 * 60 * 1000,
  });
}

// Name → photo. Both the full name and the first name lead to the photo; a
// name two people share leads nowhere (initials rather than the wrong face),
// even when only one of them has a photo.
export function faceIndex(faces: Face[]): Map<string, string | null> {
  const index = new Map<string, string | null>();
  const set = (key: string, url: string | null) => {
    const k = key.trim().toLocaleLowerCase("fr");
    if (!k) return;
    index.set(k, index.has(k) && index.get(k) !== url ? null : url);
  };
  for (const v of faces) {
    set(v.name, v.avatar_url);
    if (v.display_name !== v.name) set(v.display_name, v.avatar_url);
  }
  return index;
}
