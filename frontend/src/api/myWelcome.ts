import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// La visite d'accueil d'une nouvelle personne (app/controllers/api/v1/my_welcome_controller.rb),
// comme `WelcomeController#projects` et `#discover` de la v1. 404 tant que le hub
// n'a pas allumé son écran d'accueil.

export type MyWelcome = {
  person: { id: number; name: string; first_name: string | null };
  projects: { id: number; name: string; pole: { label: string; color: string } | null }[];
  nova: { name: string | null; projects_count: number; skills: string[] };
  tools: { project: { id: number; name: string } | null; items: { id: number; kind: string; name: string }[] };
  meeting_types: { id: number; name: string }[];
};

export function useMyWelcome() {
  return useQuery<MyWelcome>({
    queryKey: ["my-welcome"],
    queryFn: ({ signal }) => api<{ my_welcome: MyWelcome }>("/my/welcome", { signal }).then((r) => r.my_welcome),
  });
}
