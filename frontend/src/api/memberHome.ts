import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/member_home (app/models/accueil_membre.rb) : l'accueil de
// l'Espace Membre, « l'accueil vivant » de la v1, pour MA fiche membre, tous
// hubs (aucun X-Hub-Id). Les phrases qui dépendent des données arrivent déjà
// écrites, dans les clés i18n de la v1. Montants en centi-Semos.

export type Visage = {
  id: number;
  nom: string;
  prenom: string;
  initiales: string;
  couleur: string;
  avatar_url: string | null;
  // La fiche de l'annuaire, seulement si la personne y figure.
  lien: string | null;
};

export type Strate = { cle: "canopee" | "arbustes" | "herbacees"; nom: string; detail: string; lien: string };

export type Billet = {
  activite_id: number;
  nom: string;
  jour: string | null;
  heures: string | null;
  lieu: string | null;
  visages: Visage[];
  autres: number;
  inscrits: number;
  compte_a_rebours: string | null;
  lien: string;
};

export type Tampon = {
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

export type Quete =
  | { etat: "gagnee" }
  | {
      etat: "en_cours";
      faits: number;
      total: number;
      pas: { cle: string; titre: string; aide: string; fait: boolean; action: { libelle: string; lien: string } | null }[];
    };

export type AccueilMembre = {
  moment: "matin" | "journee" | "soir" | "nuit";
  scene: {
    date: string;
    salut: string;
    saison: string;
    prochain: string | null;
    strates: Strate[];
    heures_de_jour: number[];
    mois: number;
    etoiles: [number, number, number][];
    racines: { principal: string; details: string[]; carte: boolean };
  };
  billets: Billet[];
  sondages: { id: number; titre: string; jusqu_au: string | null; lien: string }[];
  invitation_annuaire: boolean;
  // Porteur de jardin sans adhésion à l'association : la v1 l'envoie sur ses designs.
  vers_designs: boolean;
  quete: Quete | null;
  activites: boolean;
  herbier: { vide: boolean; tampons: Tampon[] };
  bocal:
    | { ouvert: false }
    | { ouvert: true; portefeuille: false }
    | {
        ouvert: true;
        portefeuille: true;
        solde_cents: number;
        graines: [number, number, number, number][];
        lignes: { libelle: string; montant_cents: number }[];
      };
  mercis: { de: Visage; a: { prenom: string } | null; note: string; mission: { id: number; titre: string; lien: string } }[];
  nouvelles: { recording_id: number; titre: string; par: string; corps_html: string; longue: boolean; lien: string } | null;
  nouveaux: (Visage & { ville: string | null })[];
};

const cle = ["member-home"] as const;

export function useAccueilMembre() {
  return useQuery<AccueilMembre>({
    queryKey: cle,
    queryFn: ({ signal }) => api<{ member_home: AccueilMembre }>("/my/member_home", { signal }).then((r) => r.member_home),
  });
}

// « M'ajouter à l'annuaire » ou « Plus tard » (depuis l'accueil ou l'annuaire) :
// la réponse est l'accueil relu.
export function useInvitationAnnuaire(onFait?: (geste: "join" | "snooze") => void) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (geste: "join" | "snooze") =>
      api<{ member_home: AccueilMembre }>(`/my/member_home/directory_${geste}`, { method: "POST" }).then((r) => r.member_home),
    onSuccess: (accueil, geste) => {
      onFait?.(geste);
      client.setQueryData(cle, accueil);
      // L'annuaire, lui, se relit : m'y voilà, ou son invitation se tait.
      void client.invalidateQueries({ queryKey: ["my-directory"] });
    },
  });
}

// GET /api/v1/my/herbarium (app/models/herbier_membre.rb) : « Mon herbier »,
// tous les tampons cueillis par année, et ceux qui restent à cueillir.
export type MonHerbier = {
  vide: boolean;
  compteurs: { cueillis: number; depuis: number | null; a_cueillir: number };
  a_cueillir: Tampon[];
  annees: { annee: number; tampons: Tampon[] }[];
  activites: boolean;
};

export function useMonHerbier() {
  return useQuery<MonHerbier>({
    queryKey: ["my-herbarium"],
    queryFn: ({ signal }) => api<{ herbarium: MonHerbier }>("/my/herbarium", { signal }).then((r) => r.herbarium),
  });
}
