import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type FormEvent } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { lireAnciens, signalerEcriture, usePresence, useEcrire, useFil, useGeste, useGesteGarde, useMarquerLu, useMentionnables, type Geste, type Lieu, type Message } from "../../api/messagerie";
import { dateLongue, jourDe } from "../../lib/dates";
import { cleBrouillon, ecrireBrouillon, lireBrouillon } from "./brouillon";
import { EditeurRiche, type EditeurHandle } from "./EditeurRiche";
import { texteDe } from "./riche";
import { LigneDuFil, type Actions } from "./LigneDuFil";
import { BoutonFavori, OptionsConversation, PastilleEnLigne } from "./Gestion";
import { RechercheConversation } from "./Recherche";
import { MembresDuCanal } from "./Membres";
import { phraseEcrit, useAnnonceEcrit, useEcrivent } from "./TempsReel";
import type { MapRef } from "../../api/mapRooms";
import { BoutonEnvoyer, FournisseurVisionneuse, OutilsComposer, PiecesDuComposer, useDepot, useNoteVocale, usePiecesAEnvoyer, pasPret } from "./Pieces";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { useStayAtBottom } from "./useStayAtBottom";

// Une conversation de la Messagerie : les derniers messages (relus toutes les
// 10 s), l'historique quand on remonte, le trait « Nouveaux messages » posé là
// où il était à l'ouverture, et le champ d'envoi. Ouvrir la conversation la
// marque lue, comme en v1 ; un message qui arrive pendant qu'on la lit aussi.
//
// Les messages déjà vus s'ACCUMULENT : chaque relecture rapporte les derniers,
// qui se fusionnent avec ce qu'on a (rien ne disparaît quand la fenêtre glisse),
// et l'historique repart du plus ancien qu'on ait.
// Le brouillon est celui de la v1 (même clé, même format). Chaque message porte
// son menu ··· (réagir, répondre en citant, modifier, supprimer) ; après un
// geste, le fil se recharge, le focus revient au message (au suivant s'il est
// supprimé) et la zone role=status le dit. « Répondre dans le fil » et le
// résumé d'un fil ouvrent son panneau (/messaging/:place/:id/thread/:root) ;
// « Garder de côté » pose une marque à soi. Fichiers (Joindre, glisser-déposer,
// coller) et note vocale partent avec le message (Pieces.tsx).

const avecHub = (chemin: string, hubId: number | null, extra = "") => {
  const q = [hubId ? `hub=${hubId}` : "", extra].filter(Boolean).join("&");
  return q ? `${chemin}?${q}` : chemin;
};

// La pastille du jour : « Aujourd'hui », « Hier », sinon « Jeudi 11 décembre ».
export function jourDuFil(jour: string): string {
  const aujourdhui = jourDe(new Date());
  const hier = jourDe(new Date(Date.now() - 86_400_000));
  if (jour === aujourdhui) return "Aujourd'hui";
  if (jour === hier) return "Hier";
  const texte = dateLongue(jour);
  return texte.charAt(0).toUpperCase() + texte.slice(1);
}

// The URL segments of the messaging screens. The values of the API (`canal`, `fils`…) never show up in an address.
export const PLACE_SEGMENTS: Record<Lieu, string> = { canal: "channel", direct: "direct" };
export const placeFromSegment = (segment: string | undefined): Lieu | null =>
  segment === PLACE_SEGMENTS.canal ? "canal" : segment === PLACE_SEGMENTS.direct ? "direct" : null;
const VIEW_SEGMENTS = { fils: "threads", gardes: "saved" } as const;

export const lienMessagerie = (lieu: Lieu | null, id: number | null, hubId: number | null) =>
  avecHub(`/messaging${lieu && id ? `/${PLACE_SEGMENTS[lieu]}/${id}` : ""}`, hubId);
export const lienFil = (lieu: Lieu, id: number, racine: number, hubId: number | null, extra = "") =>
  avecHub(`/messaging/${PLACE_SEGMENTS[lieu]}/${id}/thread/${racine}`, hubId, extra);
// « Voir le message » : la conversation, qui va chercher ce message et le montre.
export const lienVersMessage = (lieu: Lieu, id: number, message: number, hubId: number | null) =>
  avecHub(`/messaging/${PLACE_SEGMENTS[lieu]}/${id}`, hubId, `message=${message}`);
// One side of a map's discussion (Semisto Terranova), and one of its threads.
export const mapLink = (map: MapRef, hubId: number | null, root: number | null = null, extra = "") =>
  avecHub(`/messaging/maps/${map.id}${map.side === "client" ? "/client" : ""}${root ? `/thread/${root}` : ""}`, hubId, extra);
export const lienVue = (vue: "fils" | "gardes", hubId: number | null, extra = "") => avecHub(`/messaging/${VIEW_SEGMENTS[vue]}`, hubId, extra);

// Ramener un message au milieu de la zone qui défile, sans faire défiler la
// page (jamais `scrollIntoView`).
export function centrer(zone: HTMLElement, el: HTMLElement) {
  zone.scrollTop = Math.max(0, el.offsetTop - zone.clientHeight / 2 + el.offsetHeight / 2);
}

export const correspond = (requete: string) => typeof window.matchMedia === "function" && window.matchMedia(requete).matches;
export const auTelephone = () => correspond("(max-width: 767px)");

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-prune";

const parOrdre = (a: Message, b: Message) => a.created_at.localeCompare(b.created_at) || a.id - b.id;
const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

// « 2 nouveaux messages de Julie Exemple », « 3 nouveaux messages ».
export function annonceDesNouveaux(messages: Message[]): string {
  if (messages.length === 0) return "";
  const texte = pluriel(messages.length, "nouveau message", "nouveaux messages");
  const auteurs = new Set(messages.map((m) => m.auteur?.name ?? ""));
  const seul = auteurs.size === 1 ? [...auteurs][0] : "";
  return seul ? `${texte} de ${seul}.` : `${texte}.`;
}

// `cible` : un message à montrer en arrivant (« Voir le message » d'un gardé).
// `panneau` : la conversation compacte du panneau de la barre de navigation.
// Son retour rend la colonne du panneau (au lieu de la page /messaging), et
// quitter la conversation y revient aussi.
type Panneau = { retour: () => void; partir: (annonce: string) => void };
type Props = { hubId: number | null; userId: number; lieu: Lieu; id: number; cible?: number | null; panneau?: Panneau | null };

export function Fil({ hubId, userId, lieu, id, cible = null, panneau = null }: Props) {
  const fil = useFil(hubId, lieu, id);
  const donnees = fil.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const defilement = useRef<HTMLDivElement>(null);
  const champ = useRef<EditeurHandle>(null);

  // Ce qu'on a vu de cette conversation (le composant renaît à chaque conversation).
  const vus = useRef(new Map<number, Message>());
  const [version, setVersion] = useState(0);
  const messages = useMemo(() => [...vus.current.values()].sort(parOrdre), [version]); // eslint-disable-line react-hooks/exhaustive-deps

  // Le trait et l'existence d'un historique se lisent sur la PREMIÈRE réponse
  // fraîche (pas sur le cache) : ensuite, la conversation est lue et le trait vaudrait nul.
  const [premier, setPremier] = useState<{ frontiere: number | null } | null>(null);
  const premierPris = useRef(false);
  const [plusAnciens, setPlusAnciens] = useState(false);
  const [annonceNouveaux, setAnnonceNouveaux] = useState("");

  useEffect(() => {
    if (!donnees) return;
    const frais = donnees.messages;
    // Plus de 30 messages arrivés entre deux lectures (onglet caché, cache
    // ancien) : la fenêtre fraîche ne touche plus ce qu'on a. Garder l'ancien
    // ferait un trou dans le fil ; on repart de la fenêtre, l'historique suit.
    const trou = vus.current.size > 0 && donnees.plus_anciens && !frais.some((m) => vus.current.has(m.id));
    if (trou) {
      vus.current.clear();
      setPlusAnciens(true);
    }
    // Un message supprimé en v1 : absent de la fenêtre fraîche alors qu'il est
    // plus récent que son début, il s'en va aussi d'ici.
    const debut = frais[0];
    if (debut) {
      const ids = new Set(frais.map((m) => m.id));
      for (const m of [...vus.current.values()]) if (!ids.has(m.id) && parOrdre(m, debut) > 0) vus.current.delete(m.id);
    } else if (!donnees.plus_anciens) {
      vus.current.clear();
    }
    const nouveaux = trou ? [] : frais.filter((m) => !vus.current.has(m.id));
    for (const m of frais) vus.current.set(m.id, m);
    if (!premierPris.current) {
      if (fil.isFetchedAfterMount) {
        premierPris.current = true;
        setPremier({ frontiere: donnees.frontiere_id });
        setPlusAnciens(donnees.plus_anciens);
      }
    } else if (document.visibilityState !== "hidden") {
      const dAutrui = nouveaux.filter((m) => !m.mien);
      if (dAutrui.length > 0) {
        // Vider d'abord : une phrase identique à la précédente serait tue.
        setAnnonceNouveaux("");
        const phrase = annonceDesNouveaux(dAutrui);
        window.setTimeout(() => setAnnonceNouveaux(phrase), 50);
      }
    }
    setVersion((v) => v + 1);
  }, [donnees, fil.dataUpdatedAt, fil.isFetchedAfterMount]);

  // Marquer lu : à l'ouverture, puis à chaque message nouveau, onglet visible.
  const marquer = useMarquerLu(hubId);
  const dernier = messages[messages.length - 1]?.id ?? 0;
  const marque = useRef<number | null>(null);
  const marquerSiVisible = useCallback(() => {
    if (!premierPris.current || marque.current === dernier || document.visibilityState === "hidden") return;
    marque.current = dernier;
    marquer.mutate({ lieu, id });
  }, [dernier, lieu, id, marquer]);
  useEffect(() => {
    marquerSiVisible();
    document.addEventListener("visibilitychange", marquerSiVisible);
    return () => document.removeEventListener("visibilitychange", marquerSiVisible);
  }, [marquerSiVisible, premier]);

  // Au téléphone, la colonne est masquée : le focus va au titre de la
  // conversation. Ailleurs aussi quand on arrive d'un geste qui le demande
  // (« Écrire » du nouveau message direct) ; l'historique l'oublie ensuite,
  // pour qu'un retour arrière ne le rejoue pas.
  const location = useLocation();
  const naviguerIci = useNavigate();
  // Dans le panneau, la colonne s'efface aussi : le focus va toujours au titre.
  const focusDemande = useRef(!panneau && Boolean((location.state as { focusTitre?: boolean } | null)?.focusTitre));
  useEffect(() => {
    if (!premier) return;
    if (auTelephone() || focusDemande.current || panneau) titre.current?.focus();
    if (focusDemande.current) {
      focusDemande.current = false;
      naviguerIci({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
    }
  }, [premier]); // eslint-disable-line react-hooks/exhaustive-deps

  // Défilement : coller au bas à l'ouverture et quand on y était ; garder sous
  // les yeux le message qu'on lisait quand l'historique s'ajoute au-dessus.
  const auBas = useRef(true);
  const ancrage = useRef<{ id: number; decalage: number } | null>(null);
  const anciensPrets = useRef<{ n: number; dernierId: number | null; focus: boolean } | null>(null);
  const [annonce, setAnnonce] = useState("");

  useLayoutEffect(() => {
    const zone = defilement.current;
    if (!zone) return;
    const prets = anciensPrets.current;
    if (prets) {
      anciensPrets.current = null;
      const repere = ancrage.current && zone.querySelector<HTMLElement>(`[data-message="${ancrage.current.id}"]`);
      if (repere && ancrage.current) zone.scrollTop = repere.offsetTop - ancrage.current.decalage;
      ancrage.current = null;
      if (prets.focus && prets.dernierId) zone.querySelector<HTMLElement>(`[data-message="${prets.dernierId}"]`)?.focus({ preventScroll: true });
      setAnnonce(prets.n > 0 ? `${pluriel(prets.n, "message plus ancien chargé", "messages plus anciens chargés")}.` : "");
    } else if (auBas.current) {
      zone.scrollTop = zone.scrollHeight;
    }
  }, [version]);
  useStayAtBottom(defilement, auBas, premier !== null);

  const [anciens, setAnciens] = useState<{ enCours: boolean; erreur: boolean }>({ enCours: false, erreur: false });
  const chargerAnciens = (viaBouton: boolean) => {
    const zone = defilement.current;
    const plusAncien = messages[0];
    if (!plusAnciens || anciens.enCours || !plusAncien || !zone) return;
    const visible = [...zone.querySelectorAll<HTMLElement>("[data-message]")].find((el) => el.offsetTop + el.offsetHeight > zone.scrollTop);
    ancrage.current = visible ? { id: Number(visible.dataset.message), decalage: visible.offsetTop - zone.scrollTop } : null;
    setAnciens({ enCours: true, erreur: false });
    lireAnciens(hubId, lieu, id, plusAncien.id)
      .then((page) => {
        for (const m of page.messages) vus.current.set(m.id, m);
        setPlusAnciens(page.plus_anciens);
        anciensPrets.current = { n: page.messages.length, dernierId: page.messages[page.messages.length - 1]?.id ?? null, focus: viaBouton };
        setAnciens({ enCours: false, erreur: false });
        setVersion((v) => v + 1);
      })
      .catch(() => {
        ancrage.current = null;
        setAnciens({ enCours: false, erreur: true });
      });
  };

  // « Voir le message » : le chercher dans ce qu'on a, remonter l'historique
  // page par page s'il est plus ancien, puis le montrer et y poser le focus.
  // Retenir LAQUELLE est traitée : une nouvelle cible (un autre résultat de
  // recherche dans la même conversation) se traite à son tour.
  const cibleTraitee = useRef<number | null>(null);
  useEffect(() => {
    const zone = defilement.current;
    if (!cible || cibleTraitee.current === cible || !premier || !zone || anciens.enCours) return;
    const li = zone.querySelector<HTMLElement>(`[data-message="${cible}"]`);
    if (li) {
      cibleTraitee.current = cible;
      auBas.current = false;
      centrer(zone, li);
      li.focus({ preventScroll: true });
      return;
    }
    if (plusAnciens && !anciens.erreur) return chargerAnciens(false);
    cibleTraitee.current = cible;
    dire("Ce message n'est plus dans la conversation.");
  }, [cible, premier, version, plusAnciens, anciens.enCours]); // eslint-disable-line react-hooks/exhaustive-deps

  const surDefilement = () => {
    const zone = defilement.current;
    if (!zone) return;
    auBas.current = zone.scrollHeight - zone.scrollTop - zone.clientHeight < 48;
    if (zone.scrollTop < 80) chargerAnciens(false);
  };

  // Le brouillon de la v1, par personne et par conversation.
  const cle = cleBrouillon(userId, lieu, id);
  const [initial] = useState(() => lireBrouillon(cle));
  const [html, setHtml] = useState(initial);
  const htmlCourant = useRef(html);
  const vide = !texteDe(html);
  // Les personnes à citer : chargées au premier « @ » tapé, pas avant.
  const [veutMentions, setVeutMentions] = useState(false);
  const mentionnables = useMentionnables(hubId, lieu, id, veutMentions);
  const chargerMentions = useCallback(() => setVeutMentions(true), []);
  const [echec, setEchec] = useState<string | null>(null);
  const ecrire = useEcrire(hubId);
  const tactile = correspond("(pointer: coarse)");

  // Répondre en citant : le message cité, jusqu'à l'envoi.
  const [reponseA, setReponseA] = useState<Message | null>(null);

  // Les gestes sur un message. Le focus suit une fois le fil rechargé : le
  // message (ou son menu), le suivant après une suppression.
  const geste = useGeste(hubId);
  const [focusApres, setFocusApres] = useState<{ id: number | null; menu: boolean; envoi?: boolean } | null>(null);
  useEffect(() => {
    const zone = defilement.current;
    if (!focusApres || !zone) return;
    if (focusApres.envoi) {
      champ.current?.focus();
      setFocusApres(null);
      return;
    }
    const li = focusApres.id ? zone.querySelector<HTMLElement>(`[data-message="${focusApres.id}"]`) : null;
    const cible = li && focusApres.menu ? li.querySelector<HTMLElement>("[data-menu-message]") : li;
    (cible ?? zone).focus();
    setFocusApres(null);
  }, [focusApres, version]);

  // Une phrase identique à la précédente reçoit une espace insécable de plus :
  // le texte change, la zone le relit. Pas de minuterie qui pourrait se perdre.
  const dire = (phrase: string) => setAnnonce((a) => (a === phrase ? `${phrase}\u00a0` : phrase));
  const naviguer = useNavigate();
  // La pastille « En ligne » des participants d'un message direct.
  const autres = donnees?.conversation.participants ?? [];
  const presence = usePresence(hubId, autres.map((p) => p.id));
  const enLigne = (p: { id: number; en_ligne?: boolean }) => (presence.data ? presence.data.has(p.id) : Boolean(p.en_ligne));

  // Les fichiers et la note vocale du message à venir.
  const pj = usePiecesAEnvoyer(hubId, dire);
  const note = useNoteVocale(hubId, dire);
  const ecritureOuverte = Boolean(donnees && !donnees.conversation.lecture_seule);
  const depot = useDepot(pj.ajouter, ecritureOuverte);
  const tousLesFichiers = useMemo(() => messages.flatMap((m) => m.fichiers), [messages]);
  const rienAEnvoyer = vide && pj.signedIds.length === 0 && !note.signedId;
  // Un fichier en cours, en échec, ou un enregistrement ouvert : rien ne part.
  const bloque = pasPret(pj, note);
  const attente = bloque !== null;
  // Le motif du blocage, une fois Envoyer pressé, tant qu'il dure.
  const [blocageDit, setBlocageDit] = useState(false);
  useEffect(() => {
    if (!bloque) setBlocageDit(false);
  }, [bloque]);
  const alerte = echec ?? (blocageDit ? bloque : null);

  const lancer = (m: Message, g: Geste, reussite: string, apres: { id: number | null; menu: boolean; envoi?: boolean }) =>
    new Promise<boolean>((fini) => {
      if (geste.isPending) return fini(false);
      geste.mutate(
        { cible: { lieu, conversation: id, message: m.id }, geste: g },
        {
          onSuccess: () => {
            if (g.quoi === "supprimer") {
              vus.current.delete(m.id);
              if (reponseA?.id === m.id) setReponseA(null);
              setVersion((v) => v + 1);
            }
            dire(reussite);
            setFocusApres(apres);
            fini(true);
          },
          onError: (erreur) => {
            dire(
              erreur instanceof ApiError && erreur.code === "read_only_project"
                ? "Ce canal est en lecture seule : rien n'a changé."
                : "Ça n'a pas marché. Réessaie.",
            );
            fini(false);
          },
        },
      );
    });

  const gesteGarde = useGesteGarde(hubId);
  const garder = (m: Message) =>
    gesteGarde.mutate(m.garde_id !== null ? { quoi: "retirer", garde: m.garde_id } : { quoi: "garder", lieu, message: m.id }, {
      onSuccess: () => {
        dire(m.garde_id !== null ? "Message retiré des gardés de côté." : "Message gardé de côté.");
        setFocusApres({ id: m.id, menu: true });
      },
      onError: () => dire("Ça n'a pas marché. Réessaie."),
    });

  const actionsPour = (m: Message, i: number): Actions => ({
    lienFil: (racine) => lienFil(lieu, id, racine, hubId),
    garder: () => garder(m),
    reagir: (emoji) => {
      // Le même emoji déjà posé par moi se retire, comme un clic sur sa pastille chez Slack.
      const mienne = m.boosts.find((b) => b.mien && b.contenu === emoji);
      void lancer(
        m,
        mienne ? { quoi: "retirer_reaction", reaction: mienne.id } : { quoi: "reagir", emoji },
        mienne ? `Réaction ${emoji} retirée.` : `Réaction ${emoji} ajoutée.`,
        { id: m.id, menu: true },
      );
    },
    masquer: () => {
      if (!window.confirm("L'aperçu disparaîtra pour tout le monde. Le lien reste dans le message.")) return;
      void lancer(m, { quoi: "masquer" }, "Aperçu retiré.", { id: m.id, menu: true });
    },
    modifier: (html) =>
      lancer(m, { quoi: "modifier", html }, "Message modifié.", { id: m.id, menu: true, envoi: editeParFleche.current === m.id }).then((ok) => {
        if (ok && editeParFleche.current === m.id) editeParFleche.current = null;
        return ok;
      }),
    supprimer: () => {
      const question = m.mien
        ? "Supprimer ce message pour tout le monde ?"
        : `Supprimer définitivement le message de ${m.auteur?.name ?? "quelqu'un"} ? Il disparaîtra pour tout le monde, sans corbeille ni rattrapage.`;
      if (!window.confirm(question)) return;
      const voisin = messages[i + 1] ?? messages[i - 1] ?? null;
      void lancer(m, { quoi: "supprimer" }, "Message supprimé.", { id: voisin?.id ?? null, menu: false });
    },
    repondre: () => {
      setReponseA(m);
      champ.current?.focus();
    },
    allerA: (cite) => {
      const zone = defilement.current;
      const li = zone?.querySelector<HTMLElement>(`[data-message="${cite}"]`);
      if (zone && li) {
        centrer(zone, li);
        li.focus({ preventScroll: true });
        return true;
      }
      dire("Le message cité est plus ancien : affiche les messages plus anciens pour le retrouver.");
      return false;
    },
  });

  const changer = (valeur: string) => {
    // « … écrit » chez les autres, quand le texte change vraiment (pas à l'ouverture).
    if (valeur !== htmlCourant.current && texteDe(valeur)) signalerEcriture(hubId, lieu, id);
    htmlCourant.current = valeur;
    setHtml(valeur);
    ecrireBrouillon(cle, valeur);
  };
  const ecrivent = useEcrivent(lieu, id);
  const annonceEcrit = useAnnonceEcrit(lieu, id);

  const envoyer = (e?: FormEvent) => {
    e?.preventDefault();
    const envoye = champ.current?.html() ?? html;
    if (ecrire.isPending) return;
    if (bloque) {
      setEchec(null);
      return setBlocageDit(true);
    }
    const fichiers = pj.signedIds;
    const voix = note.signedId;
    if (!texteDe(envoye) && fichiers.length === 0 && !voix) return;
    setEchec(null);
    setAnnonce("");
    auBas.current = true;
    ecrire.mutate(
      { lieu, id, html: texteDe(envoye) ? envoye : "", reponseA: reponseA?.id ?? null, fichiers, note: voix },
      {
        onSuccess: () => {
          pj.vider();
          note.vider();
          // Ce qui a été tapé pendant l'envoi reste dans le champ.
          if (htmlCourant.current === envoye) {
            champ.current?.vider();
            changer("");
          }
          setReponseA(null);
          setAnnonce("Message envoyé.");
          champ.current?.focus();
        },
        onError: (erreur) =>
          setEchec(
            erreur instanceof ApiError && erreur.code === "read_only_project"
              ? "Ce canal est en lecture seule : ton message n'est pas parti."
              : "Ton message n'est pas parti. Réessaie.",
          ),
      },
    );
  };

  // Échap annule la réponse en cours ; au doigt, Entrée passe à la ligne
  // (l'éditeur le sait) et l'on envoie avec le bouton.
  // Flèche haut dans un champ vide : modifier sa dernière ligne, comme en v1.
  // L'édition ainsi ouverte rend, en se fermant, le focus au champ d'envoi.
  const [aModifier, setAModifier] = useState<number | null>(null);
  const editeParFleche = useRef<number | null>(null);
  const flecheHaut = () => {
    const dernier = [...messages].reverse().find((x) => x.mien && x.editable);
    if (!dernier) return false;
    editeParFleche.current = dernier.id;
    setAModifier(dernier.id);
    return true;
  };
  const rendreLeFocus = (m: Message) => () => {
    if (editeParFleche.current !== m.id) return false;
    editeParFleche.current = null;
    champ.current?.focus();
    return true;
  };

  const echap = () => {
    if (!reponseA) return false;
    setReponseA(null);
    return true;
  };

  // « Réessayer » rend le focus au titre une fois le nouvel écran rendu.
  const [refocus, setRefocus] = useState(false);
  useEffect(() => {
    if (!refocus || fil.isFetching) return;
    titre.current?.focus();
    setRefocus(false);
  }, [refocus, fil.isFetching, fil.status]);

  const retour = panneau ? (
    <button
      type="button"
      onClick={panneau.retour}
      className="inline-flex min-h-11 items-center gap-1 self-start rounded-lg bg-transparent px-1 font-bold text-prune hover:underline focus-visible:outline-2 focus-visible:outline-prune"
    >
      <span aria-hidden="true">‹</span> Conversations
    </button>
  ) : (
    <Link
      to={lienMessagerie(null, null, hubId)}
      className="inline-flex min-h-11 items-center gap-1 self-start font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune md:hidden"
    >
      <span aria-hidden="true">‹</span> Conversations
    </Link>
  );

  if (fil.isPending) {
    return (
      <div className={`flex flex-col gap-3 ${panneau ? "" : "p-4 md:p-6"}`}>
        {retour}
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la conversation…
        </p>
        <Squelette />
      </div>
    );
  }

  if (fil.isError && !donnees) {
    const introuvable = fil.error instanceof ApiError && fil.error.status === 404;
    return (
      <div className={`flex flex-col gap-3 ${panneau ? "" : "p-4 md:p-6"}`}>
        {retour}
        <h2 id="fil-titre" ref={titre} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
          {introuvable ? "Conversation introuvable" : "Conversation indisponible"}
        </h2>
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">
            {introuvable ? "Cette conversation n'existe pas, ou tu n'y as pas accès dans ce hub." : "Impossible de charger cette conversation."}
          </p>
          {!introuvable && (
            <button
              type="button"
              onClick={() => {
                setRefocus(true);
                void fil.refetch();
              }}
              className={`${bouton} bg-encre text-white`}
            >
              Réessayer
            </button>
          )}
        </div>
      </div>
    );
  }

  const c = donnees!.conversation;
  // On the full page the conversation fills a white card: header, messages
  // and composer get their own inner margins. The side panel stays compact.
  const carte = !panneau;
  const aideEnvoi = `${tactile ? "Le bouton Envoyer envoie ton message ; Entrée passe à la ligne." : "Entrée envoie, Maj + Entrée passe à la ligne ou ajoute un élément dans une liste ; \u2191 dans un champ vide modifie ton dernier message."} ${
    c.lieu === "canal" ? "\u00ab\u00a0@\u00a0\u00bb cite quelqu'un, \u00ab\u00a0@canal\u00a0\u00bb tout le salon." : "\u00ab\u00a0@\u00a0\u00bb cite quelqu'un."
  }`;
  const seul = !c.groupe && c.participants?.length === 1 ? c.participants[0]! : null;
  const sousTitre = [
    seul && enLigne(seul) ? <PastilleEnLigne key="en-ligne" enLigne visible /> : null,
    c.participants && c.participants.length > 1 ? (
      <span key="avec" className="min-w-0 truncate">
        Avec{" "}
        {c.participants.map((p, i) => (
          <span key={p.id}>
            {i > 0 && ", "}
            <span className="inline-flex items-center gap-1">
              {p.name}
              <PastilleEnLigne enLigne={enLigne(p)} />
            </span>
          </span>
        ))}
      </span>
    ) : null,
    c.sourdine ? <span key="sourdine">En sourdine</span> : null,
  ].filter(Boolean);

  return (
    <section
      aria-labelledby="fil-titre"
      {...depot.props}
      className={`relative flex h-full min-h-0 flex-col ${carte ? "" : "gap-2"}`}
    >
      <FournisseurVisionneuse fichiers={tousLesFichiers}>
      {depot.voile}
      <div className={carte ? "px-4 pt-2 md:hidden" : ""}>{retour}</div>
      <header className={`flex shrink-0 items-center gap-2.5 md:gap-3 ${carte ? "border-b border-encre/8 px-4 py-2.5 md:min-h-[60px] md:px-6" : ""}`}>
        <span aria-hidden="true" className="flex flex-none">
          {c.couverture ? (
            <img src={c.couverture} alt="" className="h-8 w-8 rounded-full object-cover" />
          ) : seul ? (
            <Avatar name={seul.name} size={32} present={enLigne(seul)} />
          ) : c.lieu === "canal" ? (
            <span className="inline-flex h-8 w-8 items-center justify-center rounded-icone bg-tuile-lavande text-prune">
              <Icon name="canal" size={16} />
            </span>
          ) : (
            <span className="inline-flex h-8 w-8 items-center justify-center rounded-icone bg-tuile-lavande text-pastille font-black text-prune">{(c.participants?.length ?? 0) + 1}</span>
          )}
        </span>
        <div className="min-w-0 flex-1">
          <div className="flex min-w-0 items-center gap-0.5">
            <h2
              id="fil-titre"
              ref={titre}
              tabIndex={-1}
              title={c.nom}
              className="m-0 line-clamp-2 min-w-0 text-[17px] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none md:truncate"
            >
              {c.nom}
            </h2>
            {/* On a phone the header is already full: the star lives in the ··· menu. */}
            <span className="hidden flex-none md:flex">
              <BoutonFavori hubId={hubId} c={c} dire={dire} />
            </span>
          </div>
          {sousTitre.length > 0 && (
            <p className="m-0 mt-0.5 flex min-w-0 items-center gap-1.5 text-pastille text-texte-discret">
              {sousTitre.map((morceau, i) => (
                <span key={i} className="flex min-w-0 items-center gap-1.5">
                  {i > 0 && <span aria-hidden="true">·</span>}
                  {morceau}
                </span>
              ))}
            </p>
          )}
        </div>
        <div className="flex flex-none items-center md:gap-1.5">
          {c.projet && (
            <Link
              to={`/projects/${c.projet.id}`}
              aria-label="Ouvrir le projet"
              title={`Ouvrir le projet ${c.projet.name}`}
              className={`inline-flex h-11 items-center gap-1.5 rounded-lg px-2 text-pastille font-bold text-prune no-underline hover:bg-survol-liste md:h-[29px] md:rounded-icone md:border md:border-encre/20 md:bg-white md:px-2.5 md:hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune`}
            >
              <Icon name="projets" size={14} />
              <span className="hidden lg:inline">Projet</span>
            </Link>
          )}
          {c.lieu === "canal" && <MembresDuCanal hubId={hubId} id={c.id} />}
          <RechercheConversation hubId={hubId} c={c} />
          <OptionsConversation hubId={hubId} c={c} dire={dire} partir={panneau ? panneau.partir : (annonce) => naviguer(lienMessagerie(null, null, hubId), { state: { annonce } })} />
        </div>
      </header>

      <div
        ref={defilement}
        onScroll={surDefilement}
        tabIndex={0}
        role="region"
        aria-label={`Messages de ${c.nom}`}
        className={`relative overflow-y-auto [overflow-anchor:none] focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune ${
          panneau ? "min-h-32 flex-1 rounded-2xl border border-encre/10 bg-white px-3 py-2" : "flex min-h-0 flex-1 flex-col px-2 py-3 md:px-3"
        }`}
      >
        {/* A short conversation sits at the bottom, next to the composer. */}
        {carte && <div aria-hidden="true" className="flex-1" />}
        {plusAnciens ? (
          <p className="m-0 flex justify-center py-2">
            <button type="button" onClick={() => chargerAnciens(true)} aria-disabled={anciens.enCours} className={`${bouton} text-prune underline aria-disabled:cursor-wait`}>
              {anciens.enCours ? "Chargement des messages plus anciens…" : "Afficher les messages plus anciens"}
            </button>
          </p>
        ) : (
          messages.length > 0 && premier && <p className="m-0 py-2 text-center text-sm text-texte-discret">Début de la conversation.</p>
        )}
        {anciens.erreur && (
          <p role="alert" className="m-0 text-center text-sm text-encre-douce">
            Impossible de charger les messages plus anciens.
          </p>
        )}
        {messages.length === 0 ? (
          <p className="m-0 py-6 text-center text-texte-discret">Aucun message pour l'instant.</p>
        ) : (
          <ol className="m-0 list-none p-0">
            {messages.map((m, i) => {
              const precedent = messages[i - 1];
              const nouveauJour = !precedent || jourDe(precedent.created_at) !== jourDe(m.created_at);
              const suite =
                !nouveauJour &&
                premier?.frontiere !== m.id &&
                precedent?.auteur?.id === m.auteur?.id &&
                m.auteur !== null &&
                new Date(m.created_at).getTime() - new Date(precedent!.created_at).getTime() < 5 * 60_000;
              return (
                <li key={m.id} id={`message-${m.id}`} data-message={m.id} tabIndex={-1} className="focus-visible:outline-2 focus-visible:outline-prune">
                  {nouveauJour && (
                    <p className="m-0 mb-1 mt-4 flex items-center gap-3 px-3 first:mt-1">
                      <span aria-hidden="true" className="h-px flex-1 bg-encre/8" />
                      <span className="rounded-full border border-encre/10 bg-white px-3 py-0.5 text-pastille font-bold text-texte-discret">{jourDuFil(jourDe(m.created_at))}</span>
                      <span aria-hidden="true" className="h-px flex-1 bg-encre/8" />
                    </p>
                  )}
                  {premier?.frontiere === m.id && (
                    <p className="m-0 my-2 flex items-center gap-2 px-3 text-[11px] font-black uppercase tracking-[0.06em] text-alerte">
                      <span aria-hidden="true" className="h-px flex-1 bg-alerte/35" />
                      Nouveaux messages
                    </p>
                  )}
                  <LigneDuFil
                    m={m}
                    suite={suite}
                    ecriture={!c.lecture_seule}
                    occupe={geste.isPending}
                    actions={actionsPour(m, i)}
                    mentionnables={mentionnables.data}
                    chargerMentionnables={chargerMentions}
                    modifierMaintenant={aModifier === m.id}
                    surEditionOuverte={() => setAModifier(null)}
                    rendreLeFocus={rendreLeFocus(m)}
                  />
                </li>
              );
            })}
          </ol>
        )}
      </div>

      <p role="status" className="sr-only">
        {annonce}
      </p>
      <p role="status" className="sr-only" data-testid="annonce-nouveaux">
        {annonceNouveaux}
      </p>
      <p role="status" className="sr-only" data-testid="annonce-ecrit">
        {annonceEcrit}
      </p>
      {ecrivent.length > 0 && (
        <p aria-hidden="true" className={`m-0 text-pastille italic text-texte-discret ${carte ? "px-4 pb-1 md:px-6" : ""}`} data-testid="ecrit">
          {phraseEcrit(ecrivent)}
        </p>
      )}

      {c.lecture_seule ? (
        <p className={`m-0 rounded-xl bg-tuile-ble px-4 py-3 text-encre ${carte ? "mx-4 mb-4 md:mx-6" : ""}`}>
          {c.archive
            ? "Ce projet est archivé, son canal est en lecture seule. Pour y écrire à nouveau, un membre du projet doit le désarchiver."
            : "Tu n'es pas membre de ce projet : son canal est en lecture seule."}
        </p>
      ) : (
        <form onSubmit={envoyer} className={`flex shrink-0 scroll-mb-28 flex-col gap-1 ${carte ? "px-4 pb-4 md:px-6" : ""}`}>
          {alerte && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {alerte}
            </p>
          )}
          {reponseA && (
            <div className="flex items-center gap-2 rounded-ligne border border-encre/10 bg-canevas py-1 pl-3">
              <p className="m-0 min-w-0 flex-1 text-sm text-encre [overflow-wrap:anywhere]" id="reponse-a">
                En réponse à <span className="font-bold">{reponseA.mien ? "toi" : (reponseA.auteur?.name ?? "quelqu'un")}</span> :{" "}
                {reponseA.corps.length > 80 ? `${reponseA.corps.slice(0, 79)}…` : reponseA.corps}
              </p>
              <button
                type="button"
                onClick={() => {
                  setReponseA(null);
                  champ.current?.focus();
                }}
                className={`${bouton} text-prune underline`}
              >
                Annuler la réponse
              </button>
            </div>
          )}
          <PiecesDuComposer pj={pj} note={note} />
          <EditeurRiche
            emojis
            ref={champ}
            conversation
            onFichiers={pj.ajouter}
            id="message-a-envoyer"
            label={`Message à ${c.nom}`}
            initial={initial}
            onChange={changer}
            onEntree={() => envoyer()}
            onEchap={echap}
            onFlecheHaut={flecheHaut}
            describedBy={reponseA ? "reponse-a aide-envoi" : "aide-envoi"}
            placeholder={c.lieu === "canal" ? "Envoie un message à l'équipe…" : `Écris à ${c.nom}…`}
            mentionnables={mentionnables.data}
            chargerMentionnables={chargerMentions}
            pied={(forme) => (
              <>
                <OutilsComposer pj={pj} note={note} editeur={champ} forme={forme} />
                <BoutonEnvoyer inactif={ecrire.isPending || rienAEnvoyer || attente} envoi={ecrire.isPending} aide={tactile ? undefined : aideEnvoi} />
              </>
            )}
          />
          {/* The keyboard help: the field's description, and the send button's tooltip. */}
          <p id="aide-envoi" className="sr-only">
            {aideEnvoi}
          </p>
        </form>
      )}
      </FournisseurVisionneuse>
    </section>
  );
}

// Le temps que les derniers messages arrivent : leur silhouette, comme le
// squelette de la v1 (#1863). Muette pour le lecteur d'écran, qui entend
// « Chargement de la conversation… ».
function Squelette() {
  return (
    <ol aria-hidden="true" data-testid="squelette-fil" className="m-0 flex list-none flex-col gap-4 rounded-2xl border border-encre/10 bg-white p-3">
      {[70, 45, 85, 55, 65].map((largeur, i) => (
        <li key={i} className="flex gap-2">
          <span className="h-8 w-8 flex-none animate-pulse rounded-full bg-tuile-lavande motion-reduce:animate-none" />
          <span className="flex flex-1 flex-col gap-1.5">
            <span className="h-3 w-24 animate-pulse rounded bg-tuile-lavande motion-reduce:animate-none" />
            <span className="h-3 animate-pulse rounded bg-tuile-lavande motion-reduce:animate-none" style={{ width: `${largeur}%` }} />
          </span>
        </li>
      ))}
    </ol>
  );
}
