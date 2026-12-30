import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useLocation, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import {
  useWrite,
  useDiscussionThread,
  useAction,
  useGuardAction,
  useReadThread,
  useMentionables,
  reportWriting,
  useFollowThread,
  type Action,
  type Venue,
  type Message,
} from "../../api/messaging";
import { writeDraft, readDraft } from "./draft";
import { RichEditor, type EditorHandle } from "./RichEditor";
import { newcomersAnnouncement, center, correspond, messagingLink } from "./Thread";
import { ThreadRow, type Actions } from "./ThreadRow";
import { SendButton, ViewerSupplier, ComposerTools, ComposerRecords, useUpload, useVoiceNote, useRecordsToSend, notReady } from "./Records";
import { textOf } from "./rich";
import { Icon } from "../../ui/Icon";
import { useStayAtBottom } from "./useStayAtBottom";

// Le panneau d'un fil de discussion, d'après `messagerie/_panneau_fil` de la v1 :
// la racine en tête, ses réponses dans l'ordre, le composer au pied (sans barre
// de mise en forme, case « Envoyer aussi dans … » cochée par défaut). À droite
// de la conversation sur un grand écran, à sa place sur un petit, avec un lien
// de retour. « Ne plus suivre » / « Suivre le fil » pour soi seulement, et le
// bandeau qui le dit tant que le fil n'est pas suivi.

// La clé du brouillon de fil de la v1 : `messaging_draft_key("thread-#{champ}", racine)`.
export const threadDraftKey = (userId: number, venue: Venue, root: number) =>
  `my-semisto:messaging-draft:${userId}:thread-${venue === "canal" ? "campfire_line" : "ping_message"}:${root}`;

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;

// `cible` : une réponse à montrer en arrivant (« Voir le message » d'un gardé).
type Props = { hubId: number | null; userId: number; lieu: Venue; id: number; racine: number; cible?: number | null };

export function ThreadPanel({ hubId, userId, lieu: venue, id, racine: root, cible: target = null }: Props) {
  const thread = useDiscussionThread(hubId, venue, id, root);
  const data = thread.data;
  const title = useRef<HTMLHeadingElement>(null);
  const zone = useRef<HTMLDivElement>(null);
  const field = useRef<EditorHandle>(null);
  const [announcement, setAnnouncement] = useState("");
  const say = (sentence: string) => setAnnouncement((a) => (a === sentence ? `${sentence} ` : sentence));

  // Les fichiers et la note vocale de la réponse à venir, comme au canal.
  const pj = useRecordsToSend(hubId, say);
  const note = useVoiceNote(hubId, say);
  const upload = useUpload(pj.ajouter, Boolean(data && !data.conversation.lecture_seule));
  // Un fichier en cours, en échec, ou un enregistrement ouvert : rien ne part.
  const blocked = notReady(pj, note);
  const waiting = blocked !== null;

  // Le focus va au titre du panneau dès qu'il a de quoi s'afficher ; au
  // composer si l'on vient de « Répondre dans le fil » ; à la réponse visée
  // par « Voir le message », ramenée au milieu de la zone qui défile.
  const { state } = useLocation();
  const toComposer = Boolean((state as { composer?: boolean } | null)?.composer);
  const ready = Boolean(data) || thread.isError;
  useEffect(() => {
    if (!ready) return;
    const z = zone.current;
    const aimed = target && z ? z.querySelector<HTMLElement>(`[data-thread-message="${target}"]`) : null;
    if (z && aimed) {
      center(z, aimed);
      aimed.focus({ preventScroll: true });
    } else if (toComposer && field.current) field.current.focus();
    else title.current?.focus({ preventScroll: true });
  }, [ready]); // eslint-disable-line react-hooks/exhaustive-deps

  // Une réponse d'autrui arrivée à la relecture se dit, comme dans la
  // conversation. Celles du premier chargement se taisent.
  const views = useRef<Set<number> | null>(null);
  const [newsAnnouncement, setNewsAnnouncement] = useState("");
  useEffect(() => {
    if (!data) return;
    const ids = data.reponses.map((m) => m.id);
    if (!views.current) {
      views.current = new Set(ids);
      return;
    }
    const news = data.reponses.filter((m) => !views.current!.has(m.id) && !m.mien);
    for (const i of ids) views.current.add(i);
    if (news.length === 0 || document.visibilityState === "hidden") return;
    setNewsAnnouncement("");
    const sentence = newcomersAnnouncement(news);
    const t = window.setTimeout(() => setNewsAnnouncement(sentence), 50);
    return () => window.clearTimeout(t);
  }, [data]);

  // Échap, quand ni menu, ni liste de mentions, ni modification ne l'a pris, ferme le fil.
  const navigate = useNavigate();

  // Lu : à l'ouverture, puis à chaque nouvelle réponse, onglet visible.
  const read = useReadThread(hubId);
  const nbAnswers = data?.reponses.length ?? -1;
  const wasRead = useRef(-1);
  const readIfVisible = useCallback(() => {
    if (nbAnswers < 0 || wasRead.current === nbAnswers || document.visibilityState === "hidden") return;
    wasRead.current = nbAnswers;
    read.mutate({ lieu: venue, id, racine: root });
  }, [nbAnswers, venue, id, root, read]);
  useEffect(() => {
    readIfVisible();
    document.addEventListener("visibilitychange", readIfVisible);
    return () => document.removeEventListener("visibilitychange", readIfVisible);
  }, [readIfVisible]);

  // À l'ouverture, la racine en tête (comme en v1) ; ensuite, une réponse qui
  // arrive fait descendre si l'on était déjà en bas, ou si on vient d'envoyer.
  const toBottom = useRef(false);
  const firstTime = useRef(true);
  useEffect(() => {
    const z = zone.current;
    if (!z || nbAnswers < 0) return;
    if (!firstTime.current && toBottom.current) z.scrollTop = z.scrollHeight;
    firstTime.current = false;
    // Tout tient sans défiler : la prochaine réponse se montrera.
    toBottom.current = z.scrollHeight - z.scrollTop - z.clientHeight < 48;
  }, [nbAnswers]);
  useStayAtBottom(zone, toBottom, nbAnswers >= 0);

  // Le brouillon de fil de la v1.
  const key = threadDraftKey(userId, venue, root);
  const [initial] = useState(() => readDraft(key));
  const [html, setHtml] = useState(initial);
  const htmlCurrent = useRef(html);
  const change = (value: string) => {
    if (value !== htmlCurrent.current && textOf(value)) reportWriting(hubId, venue, id);
    htmlCurrent.current = value;
    setHtml(value);
    writeDraft(key, value);
  };
  const [also, setAlso] = useState(true);
  const [wantsMentions, setWantsMentions] = useState(false);
  const mentionables = useMentionables(hubId, venue, id, wantsMentions);
  const loadMentions = useCallback(() => setWantsMentions(true), []);
  const [failure, setFailure] = useState<string | null>(null);
  // Le motif du blocage, une fois Envoyer pressé, tant qu'il dure.
  const [saysLock, setSaysLock] = useState(false);
  useEffect(() => {
    if (!blocked) setSaysLock(false);
  }, [blocked]);
  const alert = failure ?? (saysLock ? blocked : null);
  const write = useWrite(hubId);
  const touch = correspond("(pointer: coarse)");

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
    toBottom.current = true;
    write.mutate(
      { lieu: venue, id, html: textOf(sent) ? sent : "", fil: { racine: root, aussiDansLeCanal: also }, fichiers: files, note: voice },
      {
        onSuccess: () => {
          pj.empty();
          note.empty();
          if (htmlCurrent.current === sent) {
            field.current?.empty();
            change("");
          }
          say(also ? "Réponse envoyée dans le fil et dans la conversation." : "Réponse envoyée dans le fil.");
          field.current?.focus();
        },
        onError: (error) =>
          setFailure(
            error instanceof ApiError && error.code === "read_only_project"
              ? "Ce canal est en lecture seule : ta réponse n'est pas partie."
              : "Ta réponse n'est pas partie. Réessaie.",
          ),
      },
    );
  };

  // Suivre / ne plus suivre.
  const follow = useFollowThread(hubId);
  const toggleFollowed = () => {
    if (!data || follow.isPending) return;
    const toFollowed = !data.suivi;
    follow.mutate(
      { lieu: venue, id, racine: root, suivre: toFollowed },
      {
        onSuccess: () => say(toFollowed ? "Tu suis de nouveau ce fil." : "Tu ne suis plus ce fil."),
        onError: () => say("Ça n'a pas marché. Réessaie."),
      },
    );
  };

  // Les gestes sur la racine et les réponses : ceux du fil de la conversation
  // (la clé du panneau se range sous la sienne, tout se relit d'un coup).
  const action = useAction(hubId);
  const [focusAfter, setFocusAfter] = useState<{ id: number | null; menu: boolean } | null>(null);
  useEffect(() => {
    const z = zone.current;
    if (!focusAfter || !z || thread.isFetching) return;
    const li = focusAfter.id ? z.querySelector<HTMLElement>(`[data-thread-message="${focusAfter.id}"]`) : null;
    const target = li && focusAfter.menu ? li.querySelector<HTMLElement>("[data-message-menu]") : li;
    (target ?? title.current)?.focus({ preventScroll: true });
    setFocusAfter(null);
  }, [focusAfter, thread.isFetching, data]);

  const launch = (m: Message, g: Action, success: string, after: { id: number | null; menu: boolean }) =>
    new Promise<boolean>((finished) => {
      if (action.isPending) return finished(false);
      action.mutate(
        { cible: { lieu: venue, conversation: id, message: m.id }, geste: g },
        {
          onSuccess: () => {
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

  const all = data ? [data.racine, ...data.reponses] : [];
  const actionsFor = (m: Message, i: number): Actions => ({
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
    modifier: (html) => launch(m, { quoi: "modifier", html }, "Message modifié.", { id: m.id, menu: true }),
    supprimer: () => {
      const question = m.mien
        ? "Supprimer ce message pour tout le monde ?"
        : `Supprimer définitivement le message de ${m.auteur?.name ?? "quelqu'un"} ? Il disparaîtra pour tout le monde, sans corbeille ni rattrapage.`;
      if (!window.confirm(question)) return;
      const neighbour = all[i + 1] ?? all[i - 1] ?? null;
      void launch(m, { quoi: "supprimer" }, "Message supprimé.", { id: i === 0 ? null : (neighbour?.id ?? null), menu: false });
    },
    goA: (cite) => {
      const z = zone.current;
      const li = z?.querySelector<HTMLElement>(`[data-thread-message="${cite}"]`);
      if (z && li) {
        center(z, li);
        li.focus({ preventScroll: true });
        return true;
      }
      say("Le message cité n'est pas dans ce fil : retrouve-le dans la conversation.");
      return false;
    },
  });

  const close = messagingLink(venue, id, hubId);
  const header = (name: string | null) => (
    <div className="flex shrink-0 items-center gap-2 border-b border-encre/8 px-4 py-2 lg:min-h-[60px] lg:pl-5">
      <Link to={close} className={`inline-flex min-h-11 flex-none items-center gap-1 font-bold text-prune no-underline hover:underline lg:hidden ${focus}`}>
        <span aria-hidden="true">‹</span> Retour
      </Link>
      <div className="min-w-0 flex-1">
        <h2 id="panneau-fil-titre" ref={title} tabIndex={-1} className="m-0 text-[17px] font-black leading-tight text-encre focus:outline-none">
          Fil
        </h2>
        {name && (
          <p className="m-0 mt-0.5 truncate text-pastille text-texte-discret">
            {venue === "canal" ? <span aria-hidden="true"># </span> : "Avec "}
            {name}
          </p>
        )}
      </div>
      {data?.concerne && (
        <button
          type="button"
          onClick={toggleFollowed}
          aria-disabled={follow.isPending}
          data-follow-up={data.suivi}
          title={data.suivi ? "Ne plus être notifié·e des réponses de ce fil, sauf si l'on te mentionne" : "Être de nouveau notifié·e des réponses de ce fil"}
          className={`inline-flex min-h-11 flex-none items-center gap-1.5 rounded-icone px-2 text-pastille font-bold hover:bg-survol-liste aria-disabled:cursor-wait lg:min-h-[29px] ${focus} ${data.suivi ? "text-texte-discret" : "text-prune"}`}
        >
          <Icon name={data.suivi ? "mute" : "bell"} size={14} />
          {data.suivi ? "Ne plus suivre" : "Suivre le fil"}
        </button>
      )}
      <Link
        to={close}
        aria-label="Fermer le fil"
        title="Fermer le fil"
        className={`hidden h-[29px] w-[29px] flex-none items-center justify-center rounded-icone border border-encre/20 bg-white text-prune no-underline hover:bg-canevas lg:inline-flex ${focus}`}
      >
        <Icon name="close" size={14} />
      </Link>
    </div>
  );

  const frame = "flex h-full min-h-0 min-w-0 flex-col bg-white";

  if (thread.isPending) {
    return (
      <aside aria-labelledby="panneau-fil-titre" className={frame}>
        {header(null)}
        <p role="status" className="m-0 p-4 text-texte-discret">
          Chargement du fil…
        </p>
      </aside>
    );
  }

  if (thread.isError && !data) {
    const notFound = thread.error instanceof ApiError && thread.error.status === 404;
    return (
      <aside aria-labelledby="panneau-fil-titre" className={frame}>
        {header(null)}
        <div role="alert" className="flex flex-wrap items-center gap-3 p-4">
          <p className="m-0">{notFound ? "Ce fil n'existe plus, ou tu n'y as pas accès." : "Impossible de charger ce fil."}</p>
          {!notFound && (
            <button type="button" onClick={() => void thread.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          )}
        </div>
      </aside>
    );
  }

  const d = data!;
  const c = d.conversation;
  const row = (m: Message, i: number) => (
    <ThreadRow
      m={m}
      ecriture={!c.lecture_seule}
      busy={action.isPending}
      actions={actionsFor(m, i)}
      mentionnables={mentionables.data}
      loadMentionables={loadMentions}
      inThread
    />
  );

  return (
    <aside
      aria-labelledby="panneau-fil-titre"
      {...upload.props}
      className={`relative ${frame}`}
      data-thread-panel={root}
      onKeyDown={(e) => {
        if (e.key !== "Escape" || e.defaultPrevented) return;
        e.preventDefault();
        navigate(close);
      }}
    >
      <ViewerSupplier fichiers={all.flatMap((m) => m.fichiers)}>
      {upload.veil}
      {header(c.nom)}
      {!d.suivi && (
        <p className="m-0 border-b border-encre/10 bg-fond-vide px-4 py-2 text-sm text-encre-douce">
          Tu ne suis plus ce fil. Ses réponses ne te notifient plus, sauf si l'on te mentionne. Y répondre te le fait suivre à nouveau.
        </p>
      )}
      <div
        ref={zone}
        tabIndex={0}
        role="region"
        aria-label={`Fil de ${d.racine.mien ? "ton message" : `${d.racine.auteur?.name ?? "quelqu'un"}`}`}
        onScroll={() => {
          const z = zone.current;
          if (z) toBottom.current = z.scrollHeight - z.scrollTop - z.clientHeight < 48;
        }}
        className={`relative min-h-0 flex-1 overflow-y-auto px-2 py-3 [overflow-anchor:none] ${focus}`}
      >
        <div data-thread-message={d.racine.id} tabIndex={-1} className={focus}>
          {row(d.racine, 0)}
        </div>
        {d.reponses.length > 0 && (
          <p aria-hidden="true" className="m-0 my-2 flex items-center gap-3 px-3 text-pastille font-bold text-texte-discret">
            {d.reponses.length} réponse{d.reponses.length > 1 ? "s" : ""}
            <span className="h-px flex-1 bg-encre/8" />
          </p>
        )}
        {d.reponses.length === 0 ? (
          <p className="m-0 py-4 text-center text-sm text-texte-discret">Aucune réponse pour l'instant.</p>
        ) : (
          <ol aria-label="Réponses" className="m-0 list-none p-0 pt-1">
            {d.reponses.map((m, i) => (
              <li key={m.id} data-thread-message={m.id} tabIndex={-1} className={focus}>
                {row(m, i + 1)}
              </li>
            ))}
          </ol>
        )}
      </div>

      <p role="status" className="sr-only">
        {announcement}
      </p>
      <p role="status" className="sr-only" data-testid="annonce-fil-nouvelles">
        {newsAnnouncement}
      </p>

      {c.lecture_seule ? (
        <p className="m-0 border-t border-encre/10 bg-tuile-ble px-4 py-3 text-encre">
          {c.archive ? "Ce projet est archivé, son canal est en lecture seule." : "Tu n'es pas membre de ce projet : son canal est en lecture seule."}
        </p>
      ) : (
        <form onSubmit={send} className="flex flex-col gap-1 px-4 pb-3 pt-1">
          {alert && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {alert}
            </p>
          )}
          <ComposerRecords pj={pj} note={note} />
          <RichEditor
            emojis
            ref={field}
            conversation
            onFiles={pj.ajouter}
            id={`fil-${root}`}
            label="Répondre dans le fil"
            placeholder="Répondre…"
            initial={initial}
            onChange={change}
            onEntry={() => send()}
            describedBy={`aide-fil-${root}`}
            mentionnables={mentionables.data}
            loadMentionables={loadMentions}
            withoutBar
            footer={() => (
              <>
                <ComposerTools pj={pj} note={note} editor={field} />
                <SendButton
                  inactive={write.isPending || waiting || (!textOf(html) && pj.signedIds.length === 0 && !note.signedId)}
                  envoi={write.isPending}
                  aide={touch ? undefined : "Entrée envoie, Maj + Entrée passe à la ligne ou ajoute un élément dans une liste."}
                />
              </>
            )}
          />
          <label className="flex min-h-11 items-center gap-2 text-pastille text-encre-douce lg:min-h-8">
            <input
              type="checkbox"
              checked={also}
              onChange={(e) => setAlso(e.target.checked)}
              className={`h-4 w-4 flex-none rounded border-filet-champ accent-prune ${focus}`}
            />
            <span className="min-w-0 [overflow-wrap:anywhere]">{c.lieu === "canal" ? `Envoyer aussi dans # ${c.nom}` : "Envoyer aussi dans la conversation"}</span>
          </label>
          <p id={`aide-fil-${root}`} className="sr-only">
            {touch ? "Le bouton Envoyer envoie ta réponse ; Entrée passe à la ligne." : "Entrée envoie, Maj + Entrée passe à la ligne ou ajoute un élément dans une liste."}
          </p>
        </form>
      )}
      </ViewerSupplier>
    </aside>
  );
}
