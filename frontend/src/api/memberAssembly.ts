import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// La fiche d'une Assemblée Générale de l'espace membre (Espace Membre v2,
// app/controllers/api/v1/my_assemblies_controller.rb) : lecture seule.

export type DocumentAssemblee = { id: number; filename: string; content_type: string | null; byte_size: number; download_url: string };

export type Assemblee = {
  id: number;
  date: string;
  held_on: string;
  upcoming: boolean;
  title: string | null;
  notes: string | null;
  documents: DocumentAssemblee[];
};

export function useAssembleeMembre(id: string) {
  return useQuery<Assemblee>({
    queryKey: ["my-assembly", id],
    queryFn: ({ signal }) => api<{ member_assembly: Assemblee }>(`/my/assemblies/${encodeURIComponent(id)}`, { signal }).then((r) => r.member_assembly),
    retry: false,
  });
}
