import { useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { cleMessagerie, poserEnDirect, type Lieu } from "../../api/messagerie";
import { consommateur } from "../../lib/cable";

// Le temps réel de la Messagerie, sur `MessagerieChannel` (Action Cable).
// Le serveur n'envoie que des signaux sans contenu (`Messagerie::Diffusion`) :
// « un message a bougé ici », « ta colonne a changé », « X écrit ». L'écran
// relit alors ce qu'il montre, avec ses propres droits ; rien de ce qu'il
// affiche ne vient de la websocket.
//
// Tant que l'abonnement est confirmé, le relevé toutes les 10 s s'arrête
// (`poserEnDirect`) ; il repart dès que la websocket tombe ou que le serveur
// refuse l'abonnement, et s'arrête de nouveau à la reconnexion.

type Signal =
  | { type: "message"; quoi: "cree" | "modifie" | "retire"; id: number; racine_id: number | null; dans_le_flux?: boolean }
  | { type: "colonne" }
  | { type: "ecrit"; lieu: Lieu; id: number; qui: { id: number; name: string } };

// v1 : l'indicateur « … écrit » reste allumé 6 s après le dernier signal.
export const ECRIT_PENDANT = 6_000;

// Qui écrit, par conversation : `canal-40` → personne → échéance.
const ecrivent = new Map<string, Map<number, { nom: string; jusqua: number }>>();
const ecouteursEcrit = new Set<() => void>();
const instantanes = new Map<string, string[]>();
let minuterie: ReturnType<typeof setTimeout> | undefined;

function noms(cle: string): string[] {
  const maintenant = Date.now();
  const actifs = [...(ecrivent.get(cle)?.values() ?? [])].filter((e) => e.jusqua > maintenant).map((e) => e.nom);
  const avant = instantanes.get(cle);
  if (avant && avant.length === actifs.length && avant.every((n, i) => n === actifs[i])) return avant;
  instantanes.set(cle, actifs);
  return actifs;
}

function prevenir() {
  clearTimeout(minuterie);
  const maintenant = Date.now();
  let prochaine = Infinity;
  for (const [cle, gens] of ecrivent) {
    for (const [qui, e] of gens) {
      if (e.jusqua <= maintenant) gens.delete(qui);
      else prochaine = Math.min(prochaine, e.jusqua);
    }
    if (gens.size === 0) ecrivent.delete(cle);
  }
  for (const f of ecouteursEcrit) f();
  if (prochaine < Infinity) minuterie = setTimeout(prevenir, prochaine - maintenant);
}

export function noterEcriture(lieu: Lieu, id: number, qui: { id: number; name: string }) {
  const cle = `${lieu}-${id}`;
  const gens = ecrivent.get(cle) ?? new Map();
  gens.set(qui.id, { nom: qui.name, jusqua: Date.now() + ECRIT_PENDANT });
  ecrivent.set(cle, gens);
  prevenir();
}

// Les personnes qui écrivent en ce moment dans cette conversation.
export function useEcrivent(lieu: Lieu, id: number): string[] {
  const cle = `${lieu}-${id}`;
  return useSyncExternalStore(
    (f) => {
      ecouteursEcrit.add(f);
      return () => ecouteursEcrit.delete(f);
    },
    () => noms(cle),
    () => noms(cle),
  );
}

// « Julie écrit… », « Julie et Malik écrivent… », « Plusieurs personnes écrivent… ».
export function phraseEcrit(gens: string[]): string {
  if (gens.length === 0) return "";
  if (gens.length === 1) return `${gens[0]} écrit…`;
  if (gens.length === 2) return `${gens[0]} et ${gens[1]} écrivent…`;
  return "Plusieurs personnes écrivent…";
}

// L'annonce au lecteur d'écran, avec retenue : une fois par personne et par
// conversation, puis plus rien pendant 30 s même si elle continue d'écrire.
// La phrase visible, elle, reste à l'écran sans être lue à chaque frappe.
export const REDIRE_APRES = 30_000;

export function useAnnonceEcrit(lieu: Lieu, id: number): string {
  const gens = useEcrivent(lieu, id);
  const dites = useRef(new Map<string, number>());
  const [annonce, setAnnonce] = useState("");
  useEffect(() => {
    const maintenant = Date.now();
    const neufs = gens.filter((n) => maintenant - (dites.current.get(n) ?? -Infinity) >= REDIRE_APRES);
    if (neufs.length === 0) return;
    for (const n of neufs) dites.current.set(n, maintenant);
    setAnnonce(neufs.length === 1 ? `${neufs[0]} écrit un message.` : `${neufs.join(" et ")} écrivent un message.`);
  }, [gens]);
  return annonce;
}

// L'abonnement de la Messagerie : la colonne de ce hub, et la conversation
// ouverte s'il y en a une. `hubId` : le hub réel (pas `null`) ; `hubCle` : celui
// des clés de cache (`null` = le hub de la session).
export function useTempsReel(hubId: number | null | undefined, hubCle: number | null, ouverte: { lieu: Lieu; id: number } | null) {
  const client = useQueryClient();
  const lieu = ouverte?.lieu ?? null;
  const id = ouverte?.id ?? null;

  useEffect(() => {
    const c = consommateur();
    if (!c || !hubId) return;
    const base = cleMessagerie(hubCle);
    const identifiant: Record<string, unknown> = { channel: "MessagerieChannel", hub_id: hubId };
    if (lieu && id) Object.assign(identifiant, { lieu, id });

    const abonnement = c.abonner(identifiant, {
      connecte: () => {
        poserEnDirect(true);
        // Ce qui a pu arriver pendant la coupure (ou avant l'abonnement).
        void client.invalidateQueries({ queryKey: base });
      },
      deconnecte: () => poserEnDirect(false),
      refuse: () => poserEnDirect(false),
      recu: (donnees) => {
        const s = donnees as Signal;
        if (s.type === "message" && lieu && id) {
          void client.invalidateQueries({ queryKey: [...base, "fil", lieu, id] });
          if (s.racine_id) void client.invalidateQueries({ queryKey: [...base, "fils"] });
          if (s.quoi !== "cree") void client.invalidateQueries({ queryKey: [...base, "gardes"] });
        } else if (s.type === "colonne") {
          void client.invalidateQueries({ queryKey: [...base, "sommaire"] });
          void client.invalidateQueries({ queryKey: [...base, "fils"] });
        } else if (s.type === "ecrit") {
          noterEcriture(s.lieu, s.id, s.qui);
        }
      },
    });
    return () => {
      abonnement.fermer();
      poserEnDirect(false);
    };
  }, [client, hubId, hubCle, lieu, id]);
}

// Pour les tests.
export function oublierEcritures() {
  ecrivent.clear();
  instantanes.clear();
  clearTimeout(minuterie);
}
