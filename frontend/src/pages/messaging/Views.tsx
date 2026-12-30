import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { useThreads, useGuards, useGuardAction, type Guard, type GuardAction, type GuardStatus } from "../../api/messaging";
import { TIMEZONE, itYa } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { threadLink, messagingLink, linkToMessage, viewLink } from "./Thread";

// Les deux vues de la colonne de la Messagerie, d'après la v1 :
// « Fils » (`messagerie/fils`) et « Gardés de côté » (`messagerie/saved`).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-lg px-3 text-sm font-bold ${focus}`;
const plural = (n: number, a: string, several: string) => `${n} ${n > 1 ? several : a}`;
const unread = (n: number) => `${n} réponse${n > 1 ? "s" : ""} non lue${n > 1 ? "s" : ""}`;

function Back({ hubId }: { hubId: number | null }) {
  return (
    <Link
      to={messagingLink(null, null, hubId)}
      className={`inline-flex min-h-11 items-center gap-1 self-start font-bold text-prune no-underline hover:underline md:hidden ${focus}`}
    >
      <span aria-hidden="true">‹</span> Conversations
    </Link>
  );
}

function Header({ titre: title, subtitle, titleRef }: { titre: string; subtitle: string; titleRef: React.RefObject<HTMLHeadingElement | null> }) {
  return (
    <div>
      <h2 id="vue-titre" ref={titleRef} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none md:text-2xl">
        {title}
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret">{subtitle}</p>
    </div>
  );
}

// Au téléphone, la colonne est masquée : le focus va au titre de la vue.
function useFocusToTitle(ready: boolean) {
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (ready && typeof window.matchMedia === "function" && window.matchMedia("(max-width: 767px)").matches) title.current?.focus();
  }, [ready]);
  return title;
}

export function ThreadView({ hubId }: { hubId: number | null }) {
  const threads = useThreads(hubId);
  const title = useFocusToTitle(!threads.isPending);
  return (
    <section aria-labelledby="vue-titre" className="flex flex-col gap-3">
      <Back hubId={hubId} />
      <Header titre="Fils de discussion" subtitle="Ceux que tu as démarrés, où tu as répondu, ou où l'on t'a cité." titleRef={title} />
      {threads.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des fils…
        </p>
      ) : threads.isError && !threads.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes fils.</p>
          <button type="button" onClick={() => void threads.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : threads.data.length === 0 ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-6 text-encre-douce">
          Aucun fil pour l'instant. Réponds à un message avec «&nbsp;Répondre dans le fil&nbsp;» pour en démarrer un.
        </p>
      ) : (
        <ol className="m-0 list-none divide-y divide-encre/10 rounded-2xl border border-encre/10 bg-white p-0">
          {threads.data.map((f) => (
            <li key={`${f.lieu}-${f.racine_id}`}>
              <Link
                to={threadLink(f.lieu, f.conversation_id, f.racine_id, hubId)}
                data-thread={f.racine_id}
                className={`flex items-start gap-3 rounded-2xl px-4 py-3 text-encre no-underline hover:bg-survol-liste ${focus}`}
              >
                <span aria-hidden="true" className="flex-none">
                  <Avatar name={f.auteur?.name ?? "?"} size={32} />
                </span>
                <span className="min-w-0 flex-1">
                  <span className="flex items-baseline gap-2">
                    <span className="min-w-0 truncate text-sm font-bold text-texte-discret">
                      <span aria-hidden="true">{f.lieu === "canal" ? "# " : "@ "}</span>
                      {f.nom}
                    </span>
                    {f.non_lus > 0 && (
                      <span className="flex-none rounded-full bg-encre px-1.5 text-xs font-bold leading-5 text-white">
                        <span aria-hidden="true">{f.non_lus}</span>
                        <span className="sr-only">{unread(f.non_lus)}</span>
                      </span>
                    )}
                  </span>
                  <span className={`mt-0.5 block [overflow-wrap:anywhere] ${f.non_lus > 0 ? "font-bold text-encre" : "text-encre-douce"}`}>
                    <span className="font-semibold">{f.auteur_court ?? "Quelqu'un"}</span> · {f.extrait}
                  </span>
                  <span className="mt-1 block text-xs text-texte-discret">
                    {plural(f.reponses, "réponse", "réponses")} · dernière {itYa(f.derniere)}
                  </span>
                </span>
              </Link>
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}

const whenMessage = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", timeZone: TIMEZONE }).format(new Date(iso));
const monthDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", timeZone: TIMEZONE }).format(new Date(iso));

export function GuardView({ hubId, statut: status }: { hubId: number | null; statut: GuardStatus }) {
  const guards = useGuards(hubId, status);
  const action = useGuardAction(hubId);
  const title = useFocusToTitle(!guards.isPending);
  const [announcement, setAnnouncement] = useState("");
  const say = (sentence: string) => setAnnouncement((a) => (a === sentence ? `${sentence} ` : sentence));
  const list = useRef<HTMLOListElement>(null);
  // Après un geste, la ligne quitte l'onglet (« Créer une tâche » la range
  // aussi dans les traités) : le focus va à la ligne voisine, ou au titre.
  const [focusAfter, setFocusAfter] = useState<number | "titre" | null>(null);
  useEffect(() => {
    if (focusAfter === null || guards.isFetching) return;
    const row = focusAfter === "titre" ? null : list.current?.querySelector<HTMLElement>(`[data-kept="${focusAfter}"] [data-keeps-link]`);
    (row ?? title.current)?.focus();
    setFocusAfter(null);
  }, [focusAfter, guards.isFetching, guards.data, title]);

  const act = (g: Guard, i: number, what: GuardAction["quoi"], success: string) => {
    if (action.isPending) return;
    const neighbour = guards.data?.[i + 1] ?? guards.data?.[i - 1] ?? null;
    action.mutate({ quoi: what, garde: g.id } as GuardAction, {
      onSuccess: () => {
        say(success);
        setFocusAfter(neighbour?.id ?? "titre");
      },
      onError: () => say("Ça n'a pas marché. Réessaie."),
    });
  };

  const tabs: [GuardStatus, string, string][] = [
    ["open", "À traiter", viewLink("gardes", hubId)],
    ["completed", "Traités", viewLink("gardes", hubId, "status=completed")],
  ];

  return (
    <section aria-labelledby="vue-titre" className="flex flex-col gap-3">
      <Back hubId={hubId} />
      <Header titre="Gardés de côté" subtitle="Les messages que tu as mis de côté pour y revenir. Tu es seul·e à les voir." titleRef={title} />
      <nav aria-label="Gardés de côté" className="flex gap-1 self-start rounded-lg border border-encre/14 bg-white p-0.5">
        {tabs.map(([key, label, path]) => (
          <Link
            key={key}
            to={path}
            aria-current={key === status ? "page" : undefined}
            className={`inline-flex min-h-11 items-center rounded-md px-3 text-sm no-underline ${focus} ${key === status ? "bg-tuile-lavande font-bold text-encre" : "text-texte-discret hover:text-encre"}`}
          >
            {label}
          </Link>
        ))}
      </nav>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {guards.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des messages gardés…
        </p>
      ) : guards.isError && !guards.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes messages gardés.</p>
          <button type="button" onClick={() => void guards.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : guards.data.length === 0 ? (
        <div className="rounded-2xl border border-encre/10 bg-white p-6 text-center">
          <p className="m-0 font-bold text-encre-douce">{status === "completed" ? "Aucun message traité pour l'instant." : "Aucun message à traiter."}</p>
          {status === "open" && (
            <p className="mx-auto mb-0 mt-1 max-w-sm text-sm text-texte-discret">
              Dans un canal ou un message direct, ouvre le menu ··· d'un message et choisis «&nbsp;Garder de côté&nbsp;».
            </p>
          )}
        </div>
      ) : (
        <ol ref={list} className="m-0 list-none divide-y divide-encre/10 rounded-2xl border border-encre/10 bg-white p-0">
          {guards.data.map((g, i) => {
            const venue = g.kind === "campfire" ? "canal" : "direct";
            const path =
              g.channel_id === null
                ? null
                : g.thread_root_id
                  ? threadLink(venue, g.channel_id, g.thread_root_id, hubId, `message=${g.message_id}`)
                  : linkToMessage(venue, g.channel_id, g.message_id, hubId);
            return (
              <li key={g.id} data-kept={g.id} className="flex flex-col gap-2 px-4 py-3 sm:flex-row sm:items-center">
                <div className="flex min-w-0 flex-1 items-start gap-3">
                  <span aria-hidden="true" className="flex-none">
                    <Avatar name={g.author ?? "?"} size={32} />
                  </span>
                  <div className="min-w-0 flex-1">
                    <p className="m-0 flex flex-wrap items-baseline gap-x-2 text-sm">
                      <span className="min-w-0 truncate font-bold text-texte-discret">
                        <span aria-hidden="true">{g.kind === "campfire" ? "# " : "@ "}</span>
                        {g.channel_name}
                      </span>
                      {g.message_created_at && <span className="flex-none text-xs text-texte-discret">{whenMessage(g.message_created_at)}</span>}
                    </p>
                    <p className={`m-0 mt-0.5 [overflow-wrap:anywhere] ${g.completed ? "text-texte-discret" : "text-encre"}`}>
                      <span className="font-semibold">{g.author ?? "Quelqu'un"}</span> · {g.excerpt || "un fichier"}
                    </p>
                    {g.personal_reminder_id ? (
                      <p className="m-0 mt-1 text-xs font-bold text-ton-succes">
                        <span aria-hidden="true">✓ </span>Devenu une tâche dans Mes tâches
                      </p>
                    ) : (
                      g.completed &&
                      g.completed_at && <p className="m-0 mt-1 text-xs text-texte-discret">Traité le {monthDay(g.completed_at)}</p>
                    )}
                    {path && (
                      <Link to={path} data-keeps-link className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
                        Voir le message
                      </Link>
                    )}
                  </div>
                </div>
                <div className="flex flex-none flex-wrap items-center gap-1 pl-11 sm:pl-0">
                  {g.completed ? (
                    <>
                      <button
                        type="button"
                        onClick={() => act(g, i, "rouvrir", "Message remis à traiter.")}
                        aria-disabled={action.isPending}
                        className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}
                      >
                        Remettre à traiter
                      </button>
                      <button
                        type="button"
                        onClick={() => act(g, i, "retirer", "Message retiré des gardés de côté.")}
                        aria-disabled={action.isPending}
                        aria-label="Ne plus garder de côté"
                        title="Ne plus garder de côté"
                        className={`${buttonClass} min-w-11 text-texte-discret hover:bg-survol-liste`}
                      >
                        <span aria-hidden="true">✕</span>
                      </button>
                    </>
                  ) : (
                    <>
                      {!g.personal_reminder_id && (
                        <button
                          type="button"
                          onClick={() => act(g, i, "tache", "Tâche créée dans Mes tâches.")}
                          aria-disabled={action.isPending}
                          title="En faire un rappel dans Mes tâches, avec un lien vers ce message"
                          className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}
                        >
                          <span aria-hidden="true">+</span> Créer une tâche
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => act(g, i, "fait", "Message rangé dans les traités.")}
                        aria-disabled={action.isPending}
                        title="Ranger ce message dans les traités"
                        className={`${buttonClass} border border-encre/14 bg-white text-encre hover:border-ton-succes`}
                      >
                        <span aria-hidden="true">✓</span> Fait
                      </button>
                    </>
                  )}
                </div>
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
}
