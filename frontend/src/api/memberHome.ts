import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";

// GET /api/v1/my/member_home (app/models/accueil_membre.rb): the member space
// home (#377, the « Membre » profile of the single home) for MY member record,
// all hubs (no X-Hub-Id). Every block is null (or empty) when it has nothing to
// show. Semos amounts in centi-Semos.

export type Face = {
  id: number;
  nom: string;
  prenom: string;
  avatar_url: string | null;
  // The directory profile, only when the person is in the directory.
  lien: string | null;
};

export type Stamp = {
  cle: string;
  pole: "academy" | "heroes";
  titre: string;
  date: string;
  annee: number;
  plante: string;
  inclinaison: number;
  a_cueillir: boolean;
  lien: string | null;
};

export type Thanks = { de: Face; a: { prenom: string } | null; note: string; mission: { id: number; titre: string; lien: string } };

export type MemberHome = {
  first_name: string;
  today: string;
  // The earliest association enrollment (« membre depuis »).
  member_since: string | null;
  invitation_annuaire: boolean;
  // A garden holder who is not an association member: v1 sends them to their designs.
  vers_designs: boolean;
  news: { id: number; hub: string | null; title: string; author: string | null; published_at: string; lead: string | null; url: string } | null;
  activity: { id: number; name: string; dates: string; place: string | null; carpooling: boolean; documents: number; url: string } | null;
  // null: Semos are not open in my hubs; « activate »: no wallet yet (the charter opens it).
  semos: { state: "activate" } | { state: "wallet"; balance_cents: number; month_gain_cents: number; month_gain_reason: string | null } | null;
  notebooks: { id: number; title: string; authors: string | null; cover: string | null; url: string }[];
  herbarium: { lived: number; stamps: Stamp[] } | null;
  mercis: Thanks[];
};

const key = ["member-home"] as const;

export function useMemberHome() {
  return useQuery<MemberHome>({
    queryKey: key,
    queryFn: ({ signal }) => api<{ member_home: MemberHome }>("/my/member_home", { signal }).then((r) => r.member_home),
  });
}

// « M'ajouter à l'annuaire » ou « Plus tard » (depuis l'accueil ou l'annuaire) :
// la réponse est l'accueil relu.
export function useInvitationDirectory(onDone?: (action: "join" | "snooze") => void) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (action: "join" | "snooze") =>
      api<{ member_home: MemberHome }>(`/my/member_home/directory_${action}`, { method: "POST" }).then((r) => r.member_home),
    onSuccess: (home, action) => {
      onDone?.(action);
      client.setQueryData(key, home);
      // L'annuaire et l'accueil unique se relisent : m'y voilà, ou l'invitation se tait.
      void client.invalidateQueries({ queryKey: ["my-directory"] });
      void client.invalidateQueries({ queryKey: homeQueryKey });
    },
  });
}

// GET /api/v1/my/herbarium (app/models/herbier_membre.rb) : « Mon herbier »,
// tous les tampons cueillis par année, et ceux qui restent à cueillir.
export type MyHerbarium = {
  vide: boolean;
  compteurs: { cueillis: number; depuis: number | null; a_cueillir: number };
  a_cueillir: Stamp[];
  annees: { annee: number; tampons: Stamp[] }[];
  activites: boolean;
};

export function useMyHerbarium() {
  return useQuery<MyHerbarium>({
    queryKey: ["my-herbarium"],
    queryFn: ({ signal }) => api<{ herbarium: MyHerbarium }>("/my/herbarium", { signal }).then((r) => r.herbarium),
  });
}
