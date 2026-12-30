import { useEffect, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useWorkflowAction, useWorkflow, type WorkflowDueDate, type WorkflowAction, type PageWorkflow } from "../../api/academyWorkflow";
import { openRecording } from "../../lib/v1";
import { sanitize } from "../messaging/rich";
import { SessionHeader, AppLink } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// L'onglet « Workflow » d'une session Academy, d'après l'écran v1
// `/participant_lists/:id/workflow` : avant le lancement, ce que le workflow du
// type prévoit et « Lancer le workflow » ; ensuite la publication et ses
// prérequis, qui tient quel rôle, puis les échéances datées, phase par phase,
// avec leurs gestes (envoyer un email à relire ou réessayer, décaler d'un jour,
// passer, rétablir). Qui ne fait que lire voit tout, sans geste.
// Éditer le workflow du type s'ouvre dans son écran React, comme l'email parti.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const smallClass = `inline-flex min-h-11 items-center justify-center rounded-full px-3 text-sm font-bold no-underline ${focus}`;
const cardClass = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const richBodyClass =
  "min-w-0 text-sm leading-relaxed text-encre [overflow-wrap:anywhere] [&_a]:font-bold [&_a]:text-prune [&_a]:underline [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_ul]:list-disc [&_ul]:pl-6 [&_pre]:whitespace-pre-wrap [&_pre]:[overflow-wrap:anywhere]";

const KIND: Record<string, string> = {
  task: "bg-tuile-lavande text-encre",
  email: "bg-tuile-lavande text-prune",
  event: "bg-tuile-ble text-ton-attention",
};
const STATUS: Record<string, string> = {
  planned: "bg-encre/7 text-encre-douce",
  done: "bg-tuile-pousse text-ton-succes",
  review: "bg-tuile-ble text-ton-attention",
  blocked: "bg-tuile-rose text-ton-erreur",
  failed: "bg-tuile-rose text-ton-erreur",
  task_open: "bg-tuile-ble text-ton-attention",
};

// « 9 janv. 2027 », comme `long_day` en v1.
export const shortDay = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T12:00:00Z`));

// Ce que la v1 dit après chaque geste (`academio.workflow.session.flash`).
const SUCCESS: Record<WorkflowAction["geste"], string> = {
  start: "Le workflow est lancé.",
  publish: "La session est publiée.",
  roles: "Les rôles sont enregistrés.",
  deliver: "L'email est parti.",
  skip: "Échéance passée pour cette session.",
  restore: "Échéance rétablie.",
  shift: "Échéance décalée.",
};

export function failureMessage(g: WorkflowAction, e: unknown, page: PageWorkflow | undefined): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : le workflow ne se change pas d'ici.";
    if (e.code === "no_steps") return "Le workflow de l'activité est vide.";
    if (e.code === "prerequisites_missing") {
      const missing = ((e.details as { error?: { missing?: string[] } }).error?.missing ?? [])
        .map((c) => page?.verifications.find((v) => v.cle === c)?.libelle ?? c)
        .join(", ");
      return `Pas encore. À compléter d'abord : ${missing}.`;
    }
    if (e.code === "refused" && g.geste === "deliver") return "L'email n'est pas parti. Le détail est sur la ligne.";
    if (e.code === "refused" || e.code === "invalid_days") return "Ce geste n'est pas possible sur cette échéance.";
    if (e.status === 404) return "Cette échéance est introuvable, ou tu n'y as pas accès.";
  }
  return "Ça n'a pas marché. Réessaie dans un instant.";
}

export function Workflow() {
  const { id } = useParams();
  const page = useWorkflow(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <SessionThread id={id} nom={page.data?.entete.session.nom} page="Workflow" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du workflow…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le workflow.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="workflow" />
          <Content page={page.data} id={id} />
        </>
      )}
    </div>
  );
}

function Content({ page, id }: { page: PageWorkflow; id: string | undefined }) {
  const action = useWorkflowAction(page.id, id);
  const [announcement, setAnnouncement] = useState("");
  // Un refus s'affiche près du bouton qui a agi (sa ligne, ou son bloc) : en
  // haut de l'onglet, il tomberait hors de l'écran au téléphone.
  const [error, setError] = useState<{ cle: string; message: string } | null>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);

  // Le geste réussi, la page se relit et son bouton peut disparaître (« Lancer
  // le workflow », « Envoyer », « Passer »…) APRÈS la fin du geste : la cible
  // est gardée, puis posée au rendu suivant si le focus est tombé sur la page.
  // Elle se lâche une fois la relecture rendue, que le focus ait dû bouger ou non.
  const target = useRef<{ id: string; page: PageWorkflow } | null>(null);
  const [tour, setTour] = useState(0);
  useEffect(() => {
    const c = target.current;
    if (!c) return;
    const active = document.activeElement;
    const lost = !active || active === document.body || !active.isConnected;
    if (lost) (document.getElementById(c.id) ?? title.current)?.focus();
    if (lost || page !== c.page) target.current = null;
  }, [page, tour]);

  const announce = (m: string) => {
    setAnnouncement("");
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setAnnouncement(m), 50);
  };

  // Le geste parti, le bouton peut disparaître (une échéance passée n'a plus
  // « Passer ») : le focus va alors au titre de sa ligne, sinon au titre de l'onglet.
  const act = (g: WorkflowAction, name: string) => {
    if (action.isPending) return;
    setError(null);
    action.mutate(g, {
      onSuccess: () => {
        announce(name ? `${name} : ${SUCCESS[g.geste].toLowerCase()}` : SUCCESS[g.geste]);
        target.current = { id: "run" in g ? `echeance-${g.run}` : "titre-workflow", page };
        setTour((t) => t + 1);
      },
      onError: (e) => {
        setError({ cle: refusalKey(g), message: failureMessage(g, e, page) });
        const active = document.activeElement;
        if (!active || active === document.body || !active.isConnected) title.current?.focus();
      },
    });
  };

  const reading = page.lecture;
  const busy = action.isPending;
  const refusal = (key: string) => (error?.cle === key ? error.message : null);

  return (
    <section aria-labelledby="titre-workflow" className="flex min-w-0 flex-col gap-6">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 id="titre-workflow" ref={title} tabIndex={-1} className="m-0 text-xl font-extrabold text-encre outline-none">
            Workflow
          </h2>
          <p className="m-0 mt-1 text-sm text-texte-discret">
            {page.type ? (
              <>
                {page.type.sous_titre}{" "}
                <AppLink url={page.type.workflow_url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                  Modifier le workflow de l'activité
                </AppLink>
              </>
            ) : (
              "Cette session n'est rattachée à aucune activité : elle n'a pas de workflow."
            )}
          </p>
        </div>
        {page.lance_le && <p className="m-0 text-sm text-texte-discret">Lancé le {shortDay(page.lance_le)}</p>}
      </div>

      {!page.lance_le ? (
        <Launch page={page} busy={busy} refus={refusal("start")} onLaunch={() => act({ geste: "start" }, "")} />
      ) : (
        <>
          <div className="grid gap-4 lg:grid-cols-2">
            <Publication page={page} busy={busy} refus={refusal("publish")} onPublish={() => act({ geste: "publish" }, "")} />
            <Roles page={page} busy={busy} refus={refusal("roles")} onSave={(roles) => act({ geste: "roles", roles }, "")} />
          </div>
          {page.phases.map((phase) => (
            <section key={phase.cle} aria-labelledby={`phase-${phase.cle}`} className="flex flex-col gap-2">
              <h3 id={`phase-${phase.cle}`} className="m-0 text-sm font-bold uppercase tracking-wide text-texte-discret">
                {phase.libelle}
              </h3>
              <ol className={`${cardClass} m-0 list-none divide-y divide-encre/7 p-0`}>
                {phase.echeances.map((e) => (
                  <DueDate key={e.id} e={e} lecture={reading} busy={busy} agir={act} refus={refusal(`run-${e.id}`)} />
                ))}
              </ol>
            </section>
          ))}
        </>
      )}
    </section>
  );
}

// La clé d'un refus : la ligne de l'échéance, sinon le geste de son bloc.
const refusalKey = (g: WorkflowAction) => ("run" in g ? `run-${g.run}` : g.geste);

function Refusal({ message, className = "" }: { message: string | null; className?: string }) {
  if (!message) return null;
  return (
    <p role="alert" className={`m-0 text-sm font-semibold text-alerte ${className}`}>
      {message}
    </p>
  );
}

function Launch({ page, busy, refus: refusal, onLaunch }: { page: PageWorkflow; busy: boolean; refus: string | null; onLaunch: () => void }) {
  return (
    <section aria-labelledby="titre-lancer" className={`${cardClass} flex flex-col gap-3 p-5`}>
      <h3 id="titre-lancer" className="m-0 text-lg font-bold text-encre">
        Lancer le workflow de cette session
      </h3>
      <p className="m-0 text-sm text-texte-discret">
        Rien ne part tant que tu n'as pas lancé le workflow. Une fois lancé, les tâches naissent dans l'onglet Tâches, les événements dans le calendrier
        du QG Academy et les emails partent à l'heure dite. Un email dont la date est déjà passée ne part jamais.
      </p>
      {page.etapes.length > 0 ? (
        <>
          <ul className="m-0 flex list-none flex-col gap-1.5 p-0 text-sm text-encre-douce">
            {page.etapes.map((s) => (
              <li key={s.id} className="flex flex-wrap items-baseline gap-x-2 gap-y-1">
                <span className="rounded-full border border-encre/10 bg-fond-vide px-2 py-0.5 text-xs font-semibold tabular-nums text-encre">{s.moment}</span>
                <span className="[overflow-wrap:anywhere]">{s.titre}</span>
                {s.cree && <span className="text-texte-discret">{s.cree}</span>}
              </li>
            ))}
          </ul>
          {!page.lecture && (
            <div>
              <button type="button" aria-disabled={busy} onClick={onLaunch} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
                Lancer le workflow
              </button>
              <Refusal message={refusal} className="mt-2" />
            </div>
          )}
        </>
      ) : (
        page.type && <p className="m-0 text-sm text-texte-discret">Le workflow de l'activité est vide. Ajoute-lui des étapes d'abord.</p>
      )}
    </section>
  );
}

function Publication({ page, busy, refus: refusal, onPublish }: { page: PageWorkflow; busy: boolean; refus: string | null; onPublish: () => void }) {
  const ready = page.verifications.every((v) => v.ok);
  return (
    <section aria-labelledby="titre-publier" className={`${cardClass} flex flex-col gap-2 p-5`}>
      <h3 id="titre-publier" className="m-0 text-lg font-bold text-encre">
        Publier
      </h3>
      {page.publiee_le ? (
        <p className="m-0 text-sm font-semibold text-ton-succes">Publiée le {shortDay(page.publiee_le)}</p>
      ) : (
        <>
          <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm">
            {page.verifications.map((v) => (
              <li key={v.cle} className={`flex items-center gap-2 ${v.ok ? "text-encre-douce" : "text-texte-discret"}`}>
                <span
                  aria-hidden="true"
                  className={`grid h-4 w-4 flex-none place-items-center rounded-full text-xs leading-none ${v.ok ? "bg-vert-action text-white" : "border border-filet-champ"}`}
                >
                  {v.ok ? "✓" : ""}
                </span>
                {v.libelle}
                <span className="sr-only">{v.ok ? ", fait" : ", à faire"}</span>
              </li>
            ))}
          </ul>
          {!page.lecture && (
            <div className="flex flex-col items-start gap-1">
              <button
                type="button"
                aria-disabled={busy || !ready}
                aria-describedby={ready ? undefined : "publier-attente"}
                onClick={() => ready && onPublish()}
                className={`${buttonClass} bg-encre text-white aria-disabled:cursor-not-allowed aria-disabled:opacity-60`}
              >
                Publier la session
              </button>
              {!ready && (
                <p id="publier-attente" className="m-0 text-xs text-texte-discret">
                  Une session ne se publie que si ses animateur·rices, ses lieux, les dates de ses séances et ses prix sont renseignés.
                </p>
              )}
              <Refusal message={refusal} />
            </div>
          )}
        </>
      )}
    </section>
  );
}

function Roles({
  page,
  busy,
  refus: refusal,
  onSave,
}: {
  page: PageWorkflow;
  busy: boolean;
  refus: string | null;
  onSave: (roles: Record<string, string>) => void;
}) {
  const [choice, setChoice] = useState<Record<string, string>>(() => Object.fromEntries(page.roles.map((r) => [r.cle, r.choisi_id ? String(r.choisi_id) : ""])));
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (!busy) onSave(choice);
  };
  return (
    <section aria-labelledby="titre-roles" className={`${cardClass} flex flex-col gap-2 p-5`}>
      <h3 id="titre-roles" className="m-0 text-lg font-bold text-encre">
        Qui fait quoi
      </h3>
      {page.lecture ? (
        <dl className="m-0 grid grid-cols-2 gap-1 text-sm">
          {page.roles.map((r) => (
            <div key={r.cle} className="contents">
              <dt className="text-texte-discret">{r.libelle}</dt>
              <dd className="m-0 text-encre">{r.titulaire ?? "Personne"}</dd>
            </div>
          ))}
        </dl>
      ) : (
        <form onSubmit={send} className="grid gap-3 sm:grid-cols-2">
          {page.roles.map((r) => (
            <label key={r.cle} className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret">
              {r.libelle}
              <select
                value={choice[r.cle] ?? ""}
                onChange={(e) => setChoice((c) => ({ ...c, [r.cle]: e.target.value }))}
                className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`}
              >
                <option value="">{r.defaut}</option>
                {page.personnes.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.nom}
                  </option>
                ))}
              </select>
            </label>
          ))}
          <div className="sm:col-span-2">
            <button type="submit" aria-disabled={busy} className={`${buttonClass} border border-encre/20 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`}>
              Enregistrer
            </button>
          </div>
          <Refusal message={refusal} className="sm:col-span-2" />
          <p className="m-0 text-xs text-texte-discret sm:col-span-2">
            Les animateur·rices n'ont pas de compte : sans personne choisie, leurs tâches vont à la coordination.
          </p>
        </form>
      )}
    </section>
  );
}

function DueDate({
  e,
  lecture: reading,
  busy,
  agir: act,
  refus: refusal,
}: {
  e: WorkflowDueDate;
  lecture: boolean;
  busy: boolean;
  agir: (g: WorkflowAction, name: string) => void;
  refus: string | null;
}) {
  const g = e.gestes;
  const name = `« ${e.titre} »`;
  const actions = !reading && (g.envoyer || g.decaler || g.passer || g.retablir);
  return (
    <li className="flex flex-wrap items-start gap-x-4 gap-y-2 px-4 py-3 sm:px-5" data-standing={e.statut}>
      <p className={`m-0 w-36 flex-none text-sm tabular-nums ${e.en_retard ? "font-semibold text-ton-erreur" : "text-texte-discret"}`}>
        {e.en_retard && <span className="sr-only">En retard, </span>}
        {e.quand}
      </p>
      <div className="min-w-0 flex-1 basis-56">
        <p id={`echeance-${e.id}`} tabIndex={-1} className="m-0 flex flex-wrap items-center gap-2 outline-none">
          <span className={`rounded-md px-1.5 py-0.5 text-xs font-semibold ${KIND[e.genre] ?? KIND.task}`}>{e.genre_libelle}</span>
          <span className="font-semibold text-encre [overflow-wrap:anywhere]">{e.titre}</span>
          <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${STATUS[e.statut] ?? "bg-encre/7 text-encre-douce"}`}>{e.statut_libelle}</span>
        </p>
        {(e.detail || e.decale) && <p className="m-0 mt-0.5 text-sm text-texte-discret">{[e.detail, e.decale].filter(Boolean).join(" · ")}</p>}
        {e.remarque && <p className={`m-0 mt-1 text-sm ${e.statut === "done" ? "text-texte-discret" : "text-ton-erreur"}`}>{e.remarque}</p>}
        {e.apercu && (
          <details className="mt-2 rounded-lg border border-encre/10 bg-fond-vide px-3 text-sm">
            <summary className={`flex min-h-11 cursor-pointer items-center font-bold text-encre ${focus}`}>Aperçu de l'email</summary>
            <p className="m-0 font-semibold text-encre">{e.apercu.sujet}</p>
            <div className={richBodyClass} dangerouslySetInnerHTML={{ __html: sanitize(e.apercu.corps_html) }} />
          </details>
        )}
      </div>
      {(e.tache_id || e.message_url || actions) && (
        <div className="flex flex-wrap items-center gap-1.5">
          {e.tache_id && (
            <a href={openRecording(e.tache_id)} aria-label={`Voir la tâche ${name}`} className={`${smallClass} text-prune underline`}>
              Voir la tâche
            </a>
          )}
          {e.message_url && (
            <AppLink url={e.message_url} aria-label={`Voir l'email ${name}`} className={`${smallClass} text-prune underline`}>
              Voir l'email
            </AppLink>
          )}
          {!reading && g.envoyer && (
            <button
              type="button"
              aria-disabled={busy}
              aria-label={`${g.envoyer === "send" ? "Envoyer" : "Réessayer"} ${name}`}
              onClick={() => act({ geste: "deliver", run: e.id }, name)}
              className={`${smallClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              {g.envoyer === "send" ? "Envoyer" : "Réessayer"}
            </button>
          )}
          {!reading &&
            g.decaler &&
            ([-1, 1] as const).map((days) => (
              <button
                key={days}
                type="button"
                aria-disabled={busy}
                aria-label={`${days < 0 ? "1 jour plus tôt" : "1 jour plus tard"} : ${name}`}
                onClick={() => act({ geste: "shift", run: e.id, jours: days }, name)}
                className={`${smallClass} border border-encre/14 bg-white text-encre-douce aria-disabled:cursor-wait aria-disabled:opacity-70`}
              >
                {days < 0 ? "1 jour plus tôt" : "1 jour plus tard"}
              </button>
            ))}
          {!reading && (g.passer || g.retablir) && (
            <button
              type="button"
              aria-disabled={busy}
              aria-label={`${g.passer ? "Passer" : "Rétablir"} ${name}`}
              onClick={() => act({ geste: g.passer ? "skip" : "restore", run: e.id }, name)}
              className={`${smallClass} border border-encre/14 bg-white text-encre-douce aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              {g.passer ? "Passer" : "Rétablir"}
            </button>
          )}
        </div>
      )}
      <Refusal message={refusal} className="basis-full" />
    </li>
  );
}
