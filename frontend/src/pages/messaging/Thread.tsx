import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type FormEvent } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { readFormer, reportWriting, usePresence, useWrite, useThread, useAction, useGuardAction, useMarkRead, useMentionables, type Action, type Venue, type Message } from "../../api/messaging";
import { longDate, dayOf } from "../../lib/dates";
import { draftKey, writeDraft, readDraft } from "./draft";
import { RichEditor, type EditorHandle } from "./RichEditor";
import { textOf } from "./rich";
import { ThreadRow, type Actions } from "./ThreadRow";
import { FavoriteButton, OptionsConversation, OnlineBadge } from "./Management";
import { ConversationSearch } from "./Search";
import { ChannelMembers } from "./Members";
import { writtenSentence, useWrittenAnnouncement, useTyping } from "./RealTime";
import type { MapRef } from "../../api/mapRooms";
import { SendButton, ViewerSupplier, ComposerTools, ComposerRecords, useUpload, useVoiceNote, useRecordsToSend, notReady } from "./Records";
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
// coller) et note vocale partent avec le message (Records.tsx).

const withHub = (path: string, hubId: number | null, extra = "") => {
  const q = [hubId ? `hub=${hubId}` : "", extra].filter(Boolean).join("&");
  return q ? `${path}?${q}` : path;
};

// La pastille du jour : « Aujourd'hui », « Hier », sinon « Jeudi 11 décembre ».
export function threadDay(day: string): string {
  const today = dayOf(new Date());
  const yesterday = dayOf(new Date(Date.now() - 86_400_000));
  if (day === today) return "Aujourd'hui";
  if (day === yesterday) return "Hier";
  const text = longDate(day);
  return text.charAt(0).toUpperCase() + text.slice(1);
}

// The URL segments of the messaging screens. The values of the API (`canal`, `fils`…) never show up in an address.
export const PLACE_SEGMENTS: Record<Venue, string> = { canal: "channel", direct: "direct" };
export const placeFromSegment = (segment: string | undefined): Venue | null =>
  segment === PLACE_SEGMENTS.canal ? "canal" : segment === PLACE_SEGMENTS.direct ? "direct" : null;
const VIEW_SEGMENTS = { fils: "threads", gardes: "saved" } as const;

export const messagingLink = (venue: Venue | null, id: number | null, hubId: number | null) =>
  withHub(`/messaging${venue && id ? `/${PLACE_SEGMENTS[venue]}/${id}` : ""}`, hubId);
export const threadLink = (venue: Venue, id: number, root: number, hubId: number | null, extra = "") =>
  withHub(`/messaging/${PLACE_SEGMENTS[venue]}/${id}/thread/${root}`, hubId, extra);
// « Voir le message » : la conversation, qui va chercher ce message et le montre.
export const linkToMessage = (venue: Venue, id: number, message: number, hubId: number | null) =>
  withHub(`/messaging/${PLACE_SEGMENTS[venue]}/${id}`, hubId, `message=${message}`);
// One side of a map's discussion (Semisto Terranova), and one of its threads.
export const mapLink = (map: MapRef, hubId: number | null, root: number | null = null, extra = "") =>
  withHub(`/messaging/maps/${map.id}${map.side === "client" ? "/client" : ""}${root ? `/thread/${root}` : ""}`, hubId, extra);
export const viewLink = (view: "fils" | "gardes", hubId: number | null, extra = "") => withHub(`/messaging/${VIEW_SEGMENTS[view]}`, hubId, extra);

// Ramener un message au milieu de la zone qui défile, sans faire défiler la
// page (jamais `scrollIntoView`).
export function center(zone: HTMLElement, el: HTMLElement) {
  zone.scrollTop = Math.max(0, el.offsetTop - zone.clientHeight / 2 + el.offsetHeight / 2);
}

export const correspond = (query: string) => typeof window.matchMedia === "function" && window.matchMedia(query).matches;
export const toPhone = () => correspond("(max-width: 767px)");

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-prune";

const byOrder = (a: Message, b: Message) => a.created_at.localeCompare(b.created_at) || a.id - b.id;
const plural = (n: number, a: string, several: string) => `${n} ${n > 1 ? several : a}`;

// « 2 nouveaux messages de Julie Exemple », « 3 nouveaux messages ».
export function newcomersAnnouncement(messages: Message[]): string {
  if (messages.length === 0) return "";
  const text = plural(messages.length, "nouveau message", "nouveaux messages");
  const authors = new Set(messages.map((m) => m.auteur?.name ?? ""));
  const single = authors.size === 1 ? [...authors][0] : "";
  return single ? `${text} de ${single}.` : `${text}.`;
}

// `cible` : un message à montrer en arrivant (« Voir le message » d'un gardé).
// `panneau` : la conversation compacte du panneau de la barre de navigation.
// Son retour rend la colonne du panneau (au lieu de la page /messaging), et
// quitter la conversation y revient aussi.
type Panel = { retour: () => void; leave: (announcement: string) => void };
type Props = { hubId: number | null; userId: number; lieu: Venue; id: number; cible?: number | null; panel?: Panel | null };

export function Thread({ hubId, userId, lieu: venue, id, cible: target = null, panel = null }: Props) {
  const thread = useThread(hubId, venue, id);
  const data = thread.data;
  const title = useRef<HTMLHeadingElement>(null);
  const scroll = useRef<HTMLDivElement>(null);
  const field = useRef<EditorHandle>(null);

  // Ce qu'on a vu de cette conversation (le composant renaît à chaque conversation).
  const seen = useRef(new Map<number, Message>());
  const [version, setVersion] = useState(0);
  const messages = useMemo(() => [...seen.current.values()].sort(byOrder), [version]); // eslint-disable-line react-hooks/exhaustive-deps

  // Le trait et l'existence d'un historique se lisent sur la PREMIÈRE réponse
  // fraîche (pas sur le cache) : ensuite, la conversation est lue et le trait vaudrait nul.
  const [first, setFirst] = useState<{ frontiere: number | null } | null>(null);
  const firstTaken = useRef(false);
  const [moreFormer, setMoreFormer] = useState(false);
  const [newAnnouncement, setNewAnnouncement] = useState("");

  useEffect(() => {
    if (!data) return;
    const fees = data.messages;
    // Plus de 30 messages arrivés entre deux lectures (onglet caché, cache
    // ancien) : la fenêtre fraîche ne touche plus ce qu'on a. Garder l'ancien
    // ferait un trou dans le fil ; on repart de la fenêtre, l'historique suit.
    const hole = seen.current.size > 0 && data.plus_anciens && !fees.some((m) => seen.current.has(m.id));
    if (hole) {
      seen.current.clear();
      setMoreFormer(true);
    }
    // Un message supprimé en v1 : absent de la fenêtre fraîche alors qu'il est
    // plus récent que son début, il s'en va aussi d'ici.
    const start = fees[0];
    if (start) {
      const ids = new Set(fees.map((m) => m.id));
      for (const m of [...seen.current.values()]) if (!ids.has(m.id) && byOrder(m, start) > 0) seen.current.delete(m.id);
    } else if (!data.plus_anciens) {
      seen.current.clear();
    }
    const fresh = hole ? [] : fees.filter((m) => !seen.current.has(m.id));
    for (const m of fees) seen.current.set(m.id, m);
    if (!firstTaken.current) {
      if (thread.isFetchedAfterMount) {
        firstTaken.current = true;
        setFirst({ frontiere: data.frontiere_id });
        setMoreFormer(data.plus_anciens);
      }
    } else if (document.visibilityState !== "hidden") {
      const others = fresh.filter((m) => !m.mien);
      if (others.length > 0) {
        // Vider d'abord : une phrase identique à la précédente serait tue.
        setNewAnnouncement("");
        const sentence = newcomersAnnouncement(others);
        window.setTimeout(() => setNewAnnouncement(sentence), 50);
      }
    }
    setVersion((v) => v + 1);
  }, [data, thread.dataUpdatedAt, thread.isFetchedAfterMount]);

  // Marquer lu : à l'ouverture, puis à chaque message nouveau, onglet visible.
  const mark = useMarkRead(hubId);
  const last = messages[messages.length - 1]?.id ?? 0;
  const marker = useRef<number | null>(null);
  const markIfVisible = useCallback(() => {
    if (!firstTaken.current || marker.current === last || document.visibilityState === "hidden") return;
    marker.current = last;
    mark.mutate({ lieu: venue, id });
  }, [last, venue, id, mark]);
  useEffect(() => {
    markIfVisible();
    document.addEventListener("visibilitychange", markIfVisible);
    return () => document.removeEventListener("visibilitychange", markIfVisible);
  }, [markIfVisible, first]);

  // Au téléphone, la colonne est masquée : le focus va au titre de la
  // conversation. Ailleurs aussi quand on arrive d'un geste qui le demande
  // (« Écrire » du nouveau message direct) ; l'historique l'oublie ensuite,
  // pour qu'un retour arrière ne le rejoue pas.
  const location = useLocation();
  const navigateHere = useNavigate();
  // Dans le panneau, la colonne s'efface aussi : le focus va toujours au titre.
  const focusRequest = useRef(!panel && Boolean((location.state as { focusTitre?: boolean } | null)?.focusTitre));
  useEffect(() => {
    if (!first) return;
    if (toPhone() || focusRequest.current || panel) title.current?.focus();
    if (focusRequest.current) {
      focusRequest.current = false;
      navigateHere({ pathname: location.pathname, search: location.search, hash: location.hash }, { replace: true, state: null });
    }
  }, [first]); // eslint-disable-line react-hooks/exhaustive-deps

  // Défilement : coller au bas à l'ouverture et quand on y était ; garder sous
  // les yeux le message qu'on lisait quand l'historique s'ajoute au-dessus.
  const toBottom = useRef(true);
  const anchoring = useRef<{ id: number; decalage: number } | null>(null);
  const formerReady = useRef<{ n: number; lastId: number | null; focus: boolean } | null>(null);
  const [announcement, setAnnouncement] = useState("");

  useLayoutEffect(() => {
    const zone = scroll.current;
    if (!zone) return;
    const ready = formerReady.current;
    if (ready) {
      formerReady.current = null;
      const landmark = anchoring.current && zone.querySelector<HTMLElement>(`[data-message="${anchoring.current.id}"]`);
      if (landmark && anchoring.current) zone.scrollTop = landmark.offsetTop - anchoring.current.decalage;
      anchoring.current = null;
      if (ready.focus && ready.lastId) zone.querySelector<HTMLElement>(`[data-message="${ready.lastId}"]`)?.focus({ preventScroll: true });
      setAnnouncement(ready.n > 0 ? `${plural(ready.n, "message plus ancien chargé", "messages plus anciens chargés")}.` : "");
    } else if (toBottom.current) {
      zone.scrollTop = zone.scrollHeight;
    }
  }, [version]);
  useStayAtBottom(scroll, toBottom, first !== null);

  const [former, setFormer] = useState<{ inProgress: boolean; erreur: boolean }>({ inProgress: false, erreur: false });
  const loadFormer = (viaButton: boolean) => {
    const zone = scroll.current;
    const olderOne = messages[0];
    if (!moreFormer || former.inProgress || !olderOne || !zone) return;
    const visible = [...zone.querySelectorAll<HTMLElement>("[data-message]")].find((el) => el.offsetTop + el.offsetHeight > zone.scrollTop);
    anchoring.current = visible ? { id: Number(visible.dataset.message), decalage: visible.offsetTop - zone.scrollTop } : null;
    setFormer({ inProgress: true, erreur: false });
    readFormer(hubId, venue, id, olderOne.id)
      .then((page) => {
        for (const m of page.messages) seen.current.set(m.id, m);
        setMoreFormer(page.plus_anciens);
        formerReady.current = { n: page.messages.length, lastId: page.messages[page.messages.length - 1]?.id ?? null, focus: viaButton };
        setFormer({ inProgress: false, erreur: false });
        setVersion((v) => v + 1);
      })
      .catch(() => {
        anchoring.current = null;
        setFormer({ inProgress: false, erreur: true });
      });
  };

  // « Voir le message » : le chercher dans ce qu'on a, remonter l'historique
  // page par page s'il est plus ancien, puis le montrer et y poser le focus.
  // Retenir LAQUELLE est traitée : une nouvelle cible (un autre résultat de
  // recherche dans la même conversation) se traite à son tour.
  const processedTarget = useRef<number | null>(null);
  useEffect(() => {
    const zone = scroll.current;
    if (!target || processedTarget.current === target || !first || !zone || former.inProgress) return;
    const li = zone.querySelector<HTMLElement>(`[data-message="${target}"]`);
    if (li) {
      processedTarget.current = target;
      toBottom.current = false;
      center(zone, li);
      li.focus({ preventScroll: true });
      return;
    }
    if (moreFormer && !former.erreur) return loadFormer(false);
    processedTarget.current = target;
    say("Ce message n'est plus dans la conversation.");
  }, [target, first, version, moreFormer, former.inProgress]); // eslint-disable-line react-hooks/exhaustive-deps

  const onScroll = () => {
    const zone = scroll.current;
    if (!zone) return;
    toBottom.current = zone.scrollHeight - zone.scrollTop - zone.clientHeight < 48;
    if (zone.scrollTop < 80) loadFormer(false);
  };

  // Le brouillon de la v1, par personne et par conversation.
  const key = draftKey(userId, venue, id);
  const [initial] = useState(() => readDraft(key));
  const [html, setHtml] = useState(initial);
  const htmlCurrent = useRef(html);
  const empty = !textOf(html);
  // Les personnes à citer : chargées au premier « @ » tapé, pas avant.
  const [wantsMentions, setWantsMentions] = useState(false);
  const mentionables = useMentionables(hubId, venue, id, wantsMentions);
  const loadMentions = useCallback(() => setWantsMentions(true), []);
  const [failure, setFailure] = useState<string | null>(null);
  const write = useWrite(hubId);
  const touch = correspond("(pointer: coarse)");

  // Répondre en citant : le message cité, jusqu'à l'envoi.
  const [aAnswer, setAAnswer] = useState<Message | null>(null);

  // Les gestes sur un message. Le focus suit une fois le fil rechargé : le
  // message (ou son menu), le suivant après une suppression.
  const action = useAction(hubId);
  const [focusAfter, setFocusAfter] = useState<{ id: number | null; menu: boolean; envoi?: boolean } | null>(null);
  useEffect(() => {
    const zone = scroll.current;
    if (!focusAfter || !zone) return;
    if (focusAfter.envoi) {
      field.current?.focus();
      setFocusAfter(null);
      return;
    }
    const li = focusAfter.id ? zone.querySelector<HTMLElement>(`[data-message="${focusAfter.id}"]`) : null;
    const target = li && focusAfter.menu ? li.querySelector<HTMLElement>("[data-message-menu]") : li;
    (target ?? zone).focus();
    setFocusAfter(null);
  }, [focusAfter, version]);

  // Une phrase identique à la précédente reçoit une espace insécable de plus :
  // le texte change, la zone le relit. Pas de minuterie qui pourrait se perdre.
  const say = (sentence: string) => setAnnouncement((a) => (a === sentence ? `${sentence}\u00a0` : sentence));
  const navigate = useNavigate();
  // La pastille « En ligne » des participants d'un message direct.
  const other = data?.conversation.participants ?? [];
  const presence = usePresence(hubId, other.map((p) => p.id));
  const online = (p: { id: number; en_ligne?: boolean }) => (presence.data ? presence.data.has(p.id) : Boolean(p.en_ligne));

  // Les fichiers et la note vocale du message à venir.
  const pj = useRecordsToSend(hubId, say);
  const note = useVoiceNote(hubId, say);
  const openWriting = Boolean(data && !data.conversation.lecture_seule);
  const upload = useUpload(pj.ajouter, openWriting);
  const allFiles = useMemo(() => messages.flatMap((m) => m.fichiers), [messages]);
  const nothingToSend = empty && pj.signedIds.length === 0 && !note.signedId;
  // Un fichier en cours, en échec, ou un enregistrement ouvert : rien ne part.
  const blocked = notReady(pj, note);
  const waiting = blocked !== null;
  // Le motif du blocage, une fois Envoyer pressé, tant qu'il dure.
  const [saysLock, setSaysLock] = useState(false);
  useEffect(() => {
    if (!blocked) setSaysLock(false);
  }, [blocked]);
  const alert = failure ?? (saysLock ? blocked : null);

  const launch = (m: Message, g: Action, success: string, after: { id: number | null; menu: boolean; envoi?: boolean }) =>
    new Promise<boolean>((finished) => {
      if (action.isPending) return finished(false);
      action.mutate(
        { cible: { lieu: venue, conversation: id, message: m.id }, geste: g },
        {
          onSuccess: () => {
            if (g.quoi === "supprimer") {
              seen.current.delete(m.id);
              if (aAnswer?.id === m.id) setAAnswer(null);
              setVersion((v) => v + 1);
            }
            say(success);
            setFocusAfter(after);
            finished(true);
          },
          onError: (error) => {
            say(
              error instanceof ApiError && error.code === "read_only_project"
                ? "Ce canal est en lecture seule : rien n'a changé."
                : "Ça n'a pas marché. Réessaie.",
            );
            finished(false);
          },
        },
      );
    });

  const guardAction = useGuardAction(hubId);
  const keep = (m: Message) =>
    guardAction.mutate(m.garde_id !== null ? { quoi: "retirer", garde: m.garde_id } : { quoi: "garder", lieu: venue, message: m.id }, {
      onSuccess: () => {
        say(m.garde_id !== null ? "Message retiré des gardés de côté." : "Message gardé de côté.");
        setFocusAfter({ id: m.id, menu: true });
      },
      onError: () => say("Ça n'a pas marché. Réessaie."),
    });

  const actionsFor = (m: Message, i: number): Actions => ({
    threadLink: (root) => threadLink(venue, id, root, hubId),
    keep: () => keep(m),
    react: (emoji) => {
      // Le même emoji déjà posé par moi se retire, comme un clic sur sa pastille chez Slack.
      const mine = m.boosts.find((b) => b.mien && b.contenu === emoji);
      void launch(
        m,
        mine ? { quoi: "retirer_reaction", reaction: mine.id } : { quoi: "reagir", emoji },
        mine ? `Réaction ${emoji} retirée.` : `Réaction ${emoji} ajoutée.`,
        { id: m.id, menu: true },
      );
    },
    hide: () => {
      if (!window.confirm("L'aperçu disparaîtra pour tout le monde. Le lien reste dans le message.")) return;
      void launch(m, { quoi: "masquer" }, "Aperçu retiré.", { id: m.id, menu: true });
    },
    modifier: (html) =>
      launch(m, { quoi: "modifier", html }, "Message modifié.", { id: m.id, menu: true, envoi: editedByArrow.current === m.id }).then((ok) => {
        if (ok && editedByArrow.current === m.id) editedByArrow.current = null;
        return ok;
      }),
    supprimer: () => {
      const question = m.mien
        ? "Supprimer ce message pour tout le monde ?"
        : `Supprimer définitivement le message de ${m.auteur?.name ?? "quelqu'un"} ? Il disparaîtra pour tout le monde, sans corbeille ni rattrapage.`;
      if (!window.confirm(question)) return;
      const neighbour = messages[i + 1] ?? messages[i - 1] ?? null;
      void launch(m, { quoi: "supprimer" }, "Message supprimé.", { id: neighbour?.id ?? null, menu: false });
    },
    repondre: () => {
      setAAnswer(m);
      field.current?.focus();
    },
    goA: (cite) => {
      const zone = scroll.current;
      const li = zone?.querySelector<HTMLElement>(`[data-message="${cite}"]`);
      if (zone && li) {
        center(zone, li);
        li.focus({ preventScroll: true });
        return true;
      }
      say("Le message cité est plus ancien : affiche les messages plus anciens pour le retrouver.");
      return false;
    },
  });

  const change = (value: string) => {
    // « … écrit » chez les autres, quand le texte change vraiment (pas à l'ouverture).
    if (value !== htmlCurrent.current && textOf(value)) reportWriting(hubId, venue, id);
    htmlCurrent.current = value;
    setHtml(value);
    writeDraft(key, value);
  };
  const typing = useTyping(venue, id);
  const writtenAnnouncement = useWrittenAnnouncement(venue, id);

  const send = (e?: FormEvent) => {
    e?.preventDefault();
    const sent = field.current?.html() ?? html;
    if (write.isPending) return;
    if (blocked) {
      setFailure(null);
      return setSaysLock(true);
    }
    const files = pj.signedIds;
    const voice = note.signedId;
    if (!textOf(sent) && files.length === 0 && !voice) return;
    setFailure(null);
    setAnnouncement("");
    toBottom.current = true;
    write.mutate(
      { lieu: venue, id, html: textOf(sent) ? sent : "", reponseA: aAnswer?.id ?? null, fichiers: files, note: voice },
      {
        onSuccess: () => {
          pj.empty();
          note.empty();
          // Ce qui a été tapé pendant l'envoi reste dans le champ.
          if (htmlCurrent.current === sent) {
            field.current?.empty();
            change("");
          }
          setAAnswer(null);
          setAnnouncement("Message envoyé.");
          field.current?.focus();
        },
        onError: (error) =>
          setFailure(
            error instanceof ApiError && error.code === "read_only_project"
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
  const [toEdit, setToEdit] = useState<number | null>(null);
  const editedByArrow = useRef<number | null>(null);
  const topArrow = () => {
    const last = [...messages].reverse().find((x) => x.mien && x.editable);
    if (!last) return false;
    editedByArrow.current = last.id;
    setToEdit(last.id);
    return true;
  };
  const renderFocus = (m: Message) => () => {
    if (editedByArrow.current !== m.id) return false;
    editedByArrow.current = null;
    field.current?.focus();
    return true;
  };

  const escape = () => {
    if (!aAnswer) return false;
    setAAnswer(null);
    return true;
  };

  // « Réessayer » rend le focus au titre une fois le nouvel écran rendu.
  const [refocus, setRefocus] = useState(false);
  useEffect(() => {
    if (!refocus || thread.isFetching) return;
    title.current?.focus();
    setRefocus(false);
  }, [refocus, thread.isFetching, thread.status]);

  const back = panel ? (
    <button
      type="button"
      onClick={panel.retour}
      className="inline-flex min-h-11 items-center gap-1 self-start rounded-lg bg-transparent px-1 font-bold text-prune hover:underline focus-visible:outline-2 focus-visible:outline-prune"
    >
      <span aria-hidden="true">‹</span> Conversations
    </button>
  ) : (
    <Link
      to={messagingLink(null, null, hubId)}
      className="inline-flex min-h-11 items-center gap-1 self-start font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune md:hidden"
    >
      <span aria-hidden="true">‹</span> Conversations
    </Link>
  );

  if (thread.isPending) {
    return (
      <div className={`flex flex-col gap-3 ${panel ? "" : "p-4 md:p-6"}`}>
        {back}
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la conversation…
        </p>
        <Skeleton />
      </div>
    );
  }

  if (thread.isError && !data) {
    const notFound = thread.error instanceof ApiError && thread.error.status === 404;
    return (
      <div className={`flex flex-col gap-3 ${panel ? "" : "p-4 md:p-6"}`}>
        {back}
        <h2 id="fil-titre" ref={title} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
          {notFound ? "Conversation introuvable" : "Conversation indisponible"}
        </h2>
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">
            {notFound ? "Cette conversation n'existe pas, ou tu n'y as pas accès dans ce hub." : "Impossible de charger cette conversation."}
          </p>
          {!notFound && (
            <button
              type="button"
              onClick={() => {
                setRefocus(true);
                void thread.refetch();
              }}
              className={`${buttonClass} bg-encre text-white`}
            >
              Réessayer
            </button>
          )}
        </div>
      </div>
    );
  }

  const c = data!.conversation;
  // On the full page the conversation fills a white card: header, messages
  // and composer get their own inner margins. The side panel stays compact.
  const card = !panel;
  const sendingHelp = `${touch ? "Le bouton Envoyer envoie ton message ; Entrée passe à la ligne." : "Entrée envoie, Maj + Entrée passe à la ligne ou ajoute un élément dans une liste ; \u2191 dans un champ vide modifie ton dernier message."} ${
    c.lieu === "canal" ? "\u00ab\u00a0@\u00a0\u00bb cite quelqu'un, \u00ab\u00a0@canal\u00a0\u00bb tout le salon." : "\u00ab\u00a0@\u00a0\u00bb cite quelqu'un."
  }`;
  const single = !c.groupe && c.participants?.length === 1 ? c.participants[0]! : null;
  const subtitle = [
    single && online(single) ? <OnlineBadge key="en-ligne" enLigne visible /> : null,
    c.participants && c.participants.length > 1 ? (
      <span key="avec" className="min-w-0 truncate">
        Avec{" "}
        {c.participants.map((p, i) => (
          <span key={p.id}>
            {i > 0 && ", "}
            <span className="inline-flex items-center gap-1">
              {p.name}
              <OnlineBadge enLigne={online(p)} />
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
      {...upload.props}
      className={`relative flex h-full min-h-0 flex-col ${card ? "" : "gap-2"}`}
    >
      <ViewerSupplier fichiers={allFiles}>
      {upload.veil}
      <div className={card ? "px-4 pt-2 md:hidden" : ""}>{back}</div>
      <header className={`flex shrink-0 items-center gap-2.5 md:gap-3 ${card ? "border-b border-encre/8 px-4 py-2.5 md:min-h-[60px] md:px-6" : ""}`}>
        <span aria-hidden="true" className="flex flex-none">
          {c.couverture ? (
            <img src={c.couverture} alt="" className="h-8 w-8 rounded-full object-cover" />
          ) : single ? (
            <Avatar name={single.name} size={32} present={online(single)} />
          ) : c.lieu === "canal" ? (
            <span className="inline-flex h-8 w-8 items-center justify-center rounded-icone bg-tuile-lavande text-prune">
              <Icon name="channel" size={16} />
            </span>
          ) : (
            <span className="inline-flex h-8 w-8 items-center justify-center rounded-icone bg-tuile-lavande text-pastille font-black text-prune">{(c.participants?.length ?? 0) + 1}</span>
          )}
        </span>
        <div className="min-w-0 flex-1">
          <div className="flex min-w-0 items-center gap-0.5">
            <h2
              id="fil-titre"
              ref={title}
              tabIndex={-1}
              title={c.nom}
              className="m-0 line-clamp-2 min-w-0 text-[17px] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none md:truncate"
            >
              {c.nom}
            </h2>
            {/* On a phone the header is already full: the star lives in the ··· menu. */}
            <span className="hidden flex-none md:flex">
              <FavoriteButton hubId={hubId} c={c} say={say} />
            </span>
          </div>
          {subtitle.length > 0 && (
            <p className="m-0 mt-0.5 flex min-w-0 items-center gap-1.5 text-pastille text-texte-discret">
              {subtitle.map((chunk, i) => (
                <span key={i} className="flex min-w-0 items-center gap-1.5">
                  {i > 0 && <span aria-hidden="true">·</span>}
                  {chunk}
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
              <Icon name="projects" size={14} />
              <span className="hidden lg:inline">Projet</span>
            </Link>
          )}
          {c.lieu === "canal" && <ChannelMembers hubId={hubId} id={c.id} />}
          <ConversationSearch hubId={hubId} c={c} />
          <OptionsConversation hubId={hubId} c={c} say={say} leave={panel ? panel.leave : (announcement) => navigate(messagingLink(null, null, hubId), { state: { annonce: announcement } })} />
        </div>
      </header>

      <div
        ref={scroll}
        onScroll={onScroll}
        tabIndex={0}
        role="region"
        aria-label={`Messages de ${c.nom}`}
        className={`relative overflow-y-auto [overflow-anchor:none] focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune ${
          panel ? "min-h-32 flex-1 rounded-2xl border border-encre/10 bg-white px-3 py-2" : "flex min-h-0 flex-1 flex-col px-2 py-3 md:px-3"
        }`}
      >
        {/* A short conversation sits at the bottom, next to the composer. */}
        {card && <div aria-hidden="true" className="flex-1" />}
        {moreFormer ? (
          <p className="m-0 flex justify-center py-2">
            <button type="button" onClick={() => loadFormer(true)} aria-disabled={former.inProgress} className={`${buttonClass} text-prune underline aria-disabled:cursor-wait`}>
              {former.inProgress ? "Chargement des messages plus anciens…" : "Afficher les messages plus anciens"}
            </button>
          </p>
        ) : (
          messages.length > 0 && first && <p className="m-0 py-2 text-center text-sm text-texte-discret">Début de la conversation.</p>
        )}
        {former.erreur && (
          <p role="alert" className="m-0 text-center text-sm text-encre-douce">
            Impossible de charger les messages plus anciens.
          </p>
        )}
        {messages.length === 0 ? (
          <p className="m-0 py-6 text-center text-texte-discret">Aucun message pour l'instant.</p>
        ) : (
          <ol className="m-0 list-none p-0">
            {messages.map((m, i) => {
              const previous = messages[i - 1];
              const newDay = !previous || dayOf(previous.created_at) !== dayOf(m.created_at);
              const continuation =
                !newDay &&
                first?.frontiere !== m.id &&
                previous?.auteur?.id === m.auteur?.id &&
                m.auteur !== null &&
                new Date(m.created_at).getTime() - new Date(previous!.created_at).getTime() < 5 * 60_000;
              return (
                <li key={m.id} id={`message-${m.id}`} data-message={m.id} tabIndex={-1} className="focus-visible:outline-2 focus-visible:outline-prune">
                  {newDay && (
                    <p className="m-0 mb-1 mt-4 flex items-center gap-3 px-3 first:mt-1">
                      <span aria-hidden="true" className="h-px flex-1 bg-encre/8" />
                      <span className="rounded-full border border-encre/10 bg-white px-3 py-0.5 text-pastille font-bold text-texte-discret">{threadDay(dayOf(m.created_at))}</span>
                      <span aria-hidden="true" className="h-px flex-1 bg-encre/8" />
                    </p>
                  )}
                  {first?.frontiere === m.id && (
                    <p className="m-0 my-2 flex items-center gap-2 px-3 text-[11px] font-black uppercase tracking-[0.06em] text-alerte">
                      <span aria-hidden="true" className="h-px flex-1 bg-alerte/35" />
                      Nouveaux messages
                    </p>
                  )}
                  <ThreadRow
                    m={m}
                    suite={continuation}
                    ecriture={!c.lecture_seule}
                    busy={action.isPending}
                    actions={actionsFor(m, i)}
                    mentionnables={mentionables.data}
                    loadMentionables={loadMentions}
                    editNow={toEdit === m.id}
                    onOpenEditing={() => setToEdit(null)}
                    renderFocus={renderFocus(m)}
                  />
                </li>
              );
            })}
          </ol>
        )}
      </div>

      <p role="status" className="sr-only">
        {announcement}
      </p>
      <p role="status" className="sr-only" data-testid="annonce-nouveaux">
        {newAnnouncement}
      </p>
      <p role="status" className="sr-only" data-testid="annonce-ecrit">
        {writtenAnnouncement}
      </p>
      {typing.length > 0 && (
        <p aria-hidden="true" className={`m-0 text-pastille italic text-texte-discret ${card ? "px-4 pb-1 md:px-6" : ""}`} data-testid="ecrit">
          {writtenSentence(typing)}
        </p>
      )}

      {c.lecture_seule ? (
        <p className={`m-0 rounded-xl bg-tuile-ble px-4 py-3 text-encre ${card ? "mx-4 mb-4 md:mx-6" : ""}`}>
          {c.archive
            ? "Ce projet est archivé, son canal est en lecture seule. Pour y écrire à nouveau, un membre du projet doit le désarchiver."
            : "Tu n'es pas membre de ce projet : son canal est en lecture seule."}
        </p>
      ) : (
        <form onSubmit={send} className={`flex shrink-0 scroll-mb-28 flex-col gap-1 ${card ? "px-4 pb-4 md:px-6" : ""}`}>
          {alert && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {alert}
            </p>
          )}
          {aAnswer && (
            <div className="flex items-center gap-2 rounded-ligne border border-encre/10 bg-canevas py-1 pl-3">
              <p className="m-0 min-w-0 flex-1 text-sm text-encre [overflow-wrap:anywhere]" id="reponse-a">
                En réponse à <span className="font-bold">{aAnswer.mien ? "toi" : (aAnswer.auteur?.name ?? "quelqu'un")}</span> :{" "}
                {aAnswer.corps.length > 80 ? `${aAnswer.corps.slice(0, 79)}…` : aAnswer.corps}
              </p>
              <button
                type="button"
                onClick={() => {
                  setAAnswer(null);
                  field.current?.focus();
                }}
                className={`${buttonClass} text-prune underline`}
              >
                Annuler la réponse
              </button>
            </div>
          )}
          <ComposerRecords pj={pj} note={note} />
          <RichEditor
            emojis
            ref={field}
            conversation
            onFiles={pj.ajouter}
            id="message-a-envoyer"
            label={`Message à ${c.nom}`}
            initial={initial}
            onChange={change}
            onEntry={() => send()}
            onEscape={escape}
            onTopArrow={topArrow}
            describedBy={aAnswer ? "reponse-a aide-envoi" : "aide-envoi"}
            placeholder={c.lieu === "canal" ? "Envoie un message à l'équipe…" : `Écris à ${c.nom}…`}
            mentionnables={mentionables.data}
            loadMentionables={loadMentions}
            footer={(shape) => (
              <>
                <ComposerTools pj={pj} note={note} editor={field} shape={shape} />
                <SendButton inactive={write.isPending || nothingToSend || waiting} envoi={write.isPending} aide={touch ? undefined : sendingHelp} />
              </>
            )}
          />
          {/* The keyboard help: the field's description, and the send button's tooltip. */}
          <p id="aide-envoi" className="sr-only">
            {sendingHelp}
          </p>
        </form>
      )}
      </ViewerSupplier>
    </section>
  );
}

// Le temps que les derniers messages arrivent : leur silhouette, comme le
// squelette de la v1 (#1863). Muette pour le lecteur d'écran, qui entend
// « Chargement de la conversation… ».
function Skeleton() {
  return (
    <ol aria-hidden="true" data-testid="squelette-fil" className="m-0 flex list-none flex-col gap-4 rounded-2xl border border-encre/10 bg-white p-3">
      {[70, 45, 85, 55, 65].map((width, i) => (
        <li key={i} className="flex gap-2">
          <span className="h-8 w-8 flex-none animate-pulse rounded-full bg-tuile-lavande motion-reduce:animate-none" />
          <span className="flex flex-1 flex-col gap-1.5">
            <span className="h-3 w-24 animate-pulse rounded bg-tuile-lavande motion-reduce:animate-none" />
            <span className="h-3 animate-pulse rounded bg-tuile-lavande motion-reduce:animate-none" style={{ width: `${width}%` }} />
          </span>
        </li>
      ))}
    </ol>
  );
}
