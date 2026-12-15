import { useEffect, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useGesteWorkflow, useWorkflow, type EcheanceWorkflow, type GesteWorkflow, type PageWorkflow } from "../../api/academyWorkflow";
import { ouvrirRecording } from "../../lib/v1";
import { assainir } from "../messagerie/riche";
import { EnteteSession, Lien } from "./EnteteSession";
import { FilSession } from "./Presences";

// L'onglet « Workflow » d'une session Academy, d'après l'écran v1
// `/participant_lists/:id/workflow` : avant le lancement, ce que le workflow du
// type prévoit et « Lancer le workflow » ; ensuite la publication et ses
// prérequis, qui tient quel rôle, puis les échéances datées, phase par phase,
// avec leurs gestes (envoyer un email à relire ou réessayer, décaler d'un jour,
// passer, rétablir). Qui ne fait que lire voit tout, sans geste.
// Éditer le workflow du type s'ouvre dans son écran React, comme l'email parti.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const petit = `inline-flex min-h-11 items-center justify-center rounded-full px-3 text-sm font-bold no-underline ${focus}`;
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const corpsRiche =
  "min-w-0 text-sm leading-relaxed text-encre [overflow-wrap:anywhere] [&_a]:font-bold [&_a]:text-prune [&_a]:underline [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_ul]:list-disc [&_ul]:pl-6 [&_pre]:whitespace-pre-wrap [&_pre]:[overflow-wrap:anywhere]";

const GENRE: Record<string, string> = {
  task: "bg-tuile-lavande text-encre",
  email: "bg-tuile-lavande text-prune",
  event: "bg-tuile-ble text-ton-attention",
};
const STATUT: Record<string, string> = {
  planned: "bg-encre/7 text-encre-douce",
  done: "bg-tuile-pousse text-ton-succes",
  review: "bg-tuile-ble text-ton-attention",
  blocked: "bg-tuile-rose text-ton-erreur",
  failed: "bg-tuile-rose text-ton-erreur",
  task_open: "bg-tuile-ble text-ton-attention",
};

// « 9 janv. 2027 », comme `long_day` en v1.
export const jourCourt = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T12:00:00Z`));

// Ce que la v1 dit après chaque geste (`academio.workflow.session.flash`).
const REUSSITE: Record<GesteWorkflow["geste"], string> = {
  start: "Le workflow est lancé.",
  publish: "La session est publiée.",
  roles: "Les rôles sont enregistrés.",
  deliver: "L'email est parti.",
  skip: "Échéance passée pour cette session.",
  restore: "Échéance rétablie.",
  shift: "Échéance décalée.",
};

export function messageEchec(g: GesteWorkflow, e: unknown, page: PageWorkflow | undefined): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : le workflow ne se change pas d'ici.";
    if (e.code === "no_steps") return "Le workflow de l'activité est vide.";
    if (e.code === "prerequisites_missing") {
      const manquants = ((e.details as { error?: { missing?: string[] } }).error?.missing ?? [])
        .map((c) => page?.verifications.find((v) => v.cle === c)?.libelle ?? c)
        .join(", ");
      return `Pas encore. À compléter d'abord : ${manquants}.`;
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
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="Workflow" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du workflow…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le workflow.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="workflow" />
          <Contenu page={page.data} id={id} />
        </>
      )}
    </div>
  );
}

function Contenu({ page, id }: { page: PageWorkflow; id: string | undefined }) {
  const geste = useGesteWorkflow(page.id, id);
  const [annonce, setAnnonce] = useState("");
  // Un refus s'affiche près du bouton qui a agi (sa ligne, ou son bloc) : en
  // haut de l'onglet, il tomberait hors de l'écran au téléphone.
  const [erreur, setErreur] = useState<{ cle: string; message: string } | null>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(minuteur.current), []);

  // Le geste réussi, la page se relit et son bouton peut disparaître (« Lancer
  // le workflow », « Envoyer », « Passer »…) APRÈS la fin du geste : la cible
  // est gardée, puis posée au rendu suivant si le focus est tombé sur la page.
  // Elle se lâche une fois la relecture rendue, que le focus ait dû bouger ou non.
  const cible = useRef<{ id: string; page: PageWorkflow } | null>(null);
  const [tour, setTour] = useState(0);
  useEffect(() => {
    const c = cible.current;
    if (!c) return;
    const actif = document.activeElement;
    const perdu = !actif || actif === document.body || !actif.isConnected;
    if (perdu) (document.getElementById(c.id) ?? titre.current)?.focus();
    if (perdu || page !== c.page) cible.current = null;
  }, [page, tour]);

  const annoncer = (m: string) => {
    setAnnonce("");
    clearTimeout(minuteur.current);
    minuteur.current = setTimeout(() => setAnnonce(m), 50);
  };

  // Le geste parti, le bouton peut disparaître (une échéance passée n'a plus
  // « Passer ») : le focus va alors au titre de sa ligne, sinon au titre de l'onglet.
  const agir = (g: GesteWorkflow, nom: string) => {
    if (geste.isPending) return;
    setErreur(null);
    geste.mutate(g, {
      onSuccess: () => {
        annoncer(nom ? `${nom} : ${REUSSITE[g.geste].toLowerCase()}` : REUSSITE[g.geste]);
        cible.current = { id: "run" in g ? `echeance-${g.run}` : "titre-workflow", page };
        setTour((t) => t + 1);
      },
      onError: (e) => {
        setErreur({ cle: cleRefus(g), message: messageEchec(g, e, page) });
        const actif = document.activeElement;
        if (!actif || actif === document.body || !actif.isConnected) titre.current?.focus();
      },
    });
  };

  const lecture = page.lecture;
  const occupe = geste.isPending;
  const refus = (cle: string) => (erreur?.cle === cle ? erreur.message : null);

  return (
    <section aria-labelledby="titre-workflow" className="flex min-w-0 flex-col gap-6">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 id="titre-workflow" ref={titre} tabIndex={-1} className="m-0 text-xl font-extrabold text-encre outline-none">
            Workflow
          </h2>
          <p className="m-0 mt-1 text-sm text-texte-discret">
            {page.type ? (
              <>
                {page.type.sous_titre}{" "}
                <Lien url={page.type.workflow_url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                  Modifier le workflow de l'activité
                </Lien>
              </>
            ) : (
              "Cette session n'est rattachée à aucune activité : elle n'a pas de workflow."
            )}
          </p>
        </div>
        {page.lance_le && <p className="m-0 text-sm text-texte-discret">Lancé le {jourCourt(page.lance_le)}</p>}
      </div>

      {!page.lance_le ? (
        <Lancement page={page} occupe={occupe} refus={refus("start")} onLancer={() => agir({ geste: "start" }, "")} />
      ) : (
        <>
          <div className="grid gap-4 lg:grid-cols-2">
            <Publication page={page} occupe={occupe} refus={refus("publish")} onPublier={() => agir({ geste: "publish" }, "")} />
            <Roles page={page} occupe={occupe} refus={refus("roles")} onEnregistrer={(roles) => agir({ geste: "roles", roles }, "")} />
          </div>
          {page.phases.map((phase) => (
            <section key={phase.cle} aria-labelledby={`phase-${phase.cle}`} className="flex flex-col gap-2">
              <h3 id={`phase-${phase.cle}`} className="m-0 text-sm font-bold uppercase tracking-wide text-texte-discret">
                {phase.libelle}
              </h3>
              <ol className={`${carte} m-0 list-none divide-y divide-encre/7 p-0`}>
                {phase.echeances.map((e) => (
                  <Echeance key={e.id} e={e} lecture={lecture} occupe={occupe} agir={agir} refus={refus(`run-${e.id}`)} />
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
const cleRefus = (g: GesteWorkflow) => ("run" in g ? `run-${g.run}` : g.geste);

function Refus({ message, className = "" }: { message: string | null; className?: string }) {
  if (!message) return null;
  return (
    <p role="alert" className={`m-0 text-sm font-semibold text-alerte ${className}`}>
      {message}
    </p>
  );
}

function Lancement({ page, occupe, refus, onLancer }: { page: PageWorkflow; occupe: boolean; refus: string | null; onLancer: () => void }) {
  return (
    <section aria-labelledby="titre-lancer" className={`${carte} flex flex-col gap-3 p-5`}>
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
              <button type="button" aria-disabled={occupe} onClick={onLancer} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
                Lancer le workflow
              </button>
              <Refus message={refus} className="mt-2" />
            </div>
          )}
        </>
      ) : (
        page.type && <p className="m-0 text-sm text-texte-discret">Le workflow de l'activité est vide. Ajoute-lui des étapes d'abord.</p>
      )}
    </section>
  );
}

function Publication({ page, occupe, refus, onPublier }: { page: PageWorkflow; occupe: boolean; refus: string | null; onPublier: () => void }) {
  const pret = page.verifications.every((v) => v.ok);
  return (
    <section aria-labelledby="titre-publier" className={`${carte} flex flex-col gap-2 p-5`}>
      <h3 id="titre-publier" className="m-0 text-lg font-bold text-encre">
        Publier
      </h3>
      {page.publiee_le ? (
        <p className="m-0 text-sm font-semibold text-ton-succes">Publiée le {jourCourt(page.publiee_le)}</p>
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
                aria-disabled={occupe || !pret}
                aria-describedby={pret ? undefined : "publier-attente"}
                onClick={() => pret && onPublier()}
                className={`${bouton} bg-encre text-white aria-disabled:cursor-not-allowed aria-disabled:opacity-60`}
              >
                Publier la session
              </button>
              {!pret && (
                <p id="publier-attente" className="m-0 text-xs text-texte-discret">
                  Une session ne se publie que si ses animateur·rices, ses lieux, les dates de ses séances et ses prix sont renseignés.
                </p>
              )}
              <Refus message={refus} />
            </div>
          )}
        </>
      )}
    </section>
  );
}

function Roles({
  page,
  occupe,
  refus,
  onEnregistrer,
}: {
  page: PageWorkflow;
  occupe: boolean;
  refus: string | null;
  onEnregistrer: (roles: Record<string, string>) => void;
}) {
  const [choix, setChoix] = useState<Record<string, string>>(() => Object.fromEntries(page.roles.map((r) => [r.cle, r.choisi_id ? String(r.choisi_id) : ""])));
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (!occupe) onEnregistrer(choix);
  };
  return (
    <section aria-labelledby="titre-roles" className={`${carte} flex flex-col gap-2 p-5`}>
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
        <form onSubmit={envoyer} className="grid gap-3 sm:grid-cols-2">
          {page.roles.map((r) => (
            <label key={r.cle} className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret">
              {r.libelle}
              <select
                value={choix[r.cle] ?? ""}
                onChange={(e) => setChoix((c) => ({ ...c, [r.cle]: e.target.value }))}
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
            <button type="submit" aria-disabled={occupe} className={`${bouton} border border-encre/20 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`}>
              Enregistrer
            </button>
          </div>
          <Refus message={refus} className="sm:col-span-2" />
          <p className="m-0 text-xs text-texte-discret sm:col-span-2">
            Les animateur·rices n'ont pas de compte : sans personne choisie, leurs tâches vont à la coordination.
          </p>
        </form>
      )}
    </section>
  );
}

function Echeance({
  e,
  lecture,
  occupe,
  agir,
  refus,
}: {
  e: EcheanceWorkflow;
  lecture: boolean;
  occupe: boolean;
  agir: (g: GesteWorkflow, nom: string) => void;
  refus: string | null;
}) {
  const g = e.gestes;
  const nom = `« ${e.titre} »`;
  const gestes = !lecture && (g.envoyer || g.decaler || g.passer || g.retablir);
  return (
    <li className="flex flex-wrap items-start gap-x-4 gap-y-2 px-4 py-3 sm:px-5" data-statut={e.statut}>
      <p className={`m-0 w-36 flex-none text-sm tabular-nums ${e.en_retard ? "font-semibold text-ton-erreur" : "text-texte-discret"}`}>
        {e.en_retard && <span className="sr-only">En retard, </span>}
        {e.quand}
      </p>
      <div className="min-w-0 flex-1 basis-56">
        <p id={`echeance-${e.id}`} tabIndex={-1} className="m-0 flex flex-wrap items-center gap-2 outline-none">
          <span className={`rounded-md px-1.5 py-0.5 text-xs font-semibold ${GENRE[e.genre] ?? GENRE.task}`}>{e.genre_libelle}</span>
          <span className="font-semibold text-encre [overflow-wrap:anywhere]">{e.titre}</span>
          <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${STATUT[e.statut] ?? "bg-encre/7 text-encre-douce"}`}>{e.statut_libelle}</span>
        </p>
        {(e.detail || e.decale) && <p className="m-0 mt-0.5 text-sm text-texte-discret">{[e.detail, e.decale].filter(Boolean).join(" · ")}</p>}
        {e.remarque && <p className={`m-0 mt-1 text-sm ${e.statut === "done" ? "text-texte-discret" : "text-ton-erreur"}`}>{e.remarque}</p>}
        {e.apercu && (
          <details className="mt-2 rounded-lg border border-encre/10 bg-fond-vide px-3 text-sm">
            <summary className={`flex min-h-11 cursor-pointer items-center font-bold text-encre ${focus}`}>Aperçu de l'email</summary>
            <p className="m-0 font-semibold text-encre">{e.apercu.sujet}</p>
            <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: assainir(e.apercu.corps_html) }} />
          </details>
        )}
      </div>
      {(e.tache_id || e.message_url || gestes) && (
        <div className="flex flex-wrap items-center gap-1.5">
          {e.tache_id && (
            <a href={ouvrirRecording(e.tache_id)} aria-label={`Voir la tâche ${nom}`} className={`${petit} text-prune underline`}>
              Voir la tâche
            </a>
          )}
          {e.message_url && (
            <Lien url={e.message_url} aria-label={`Voir l'email ${nom}`} className={`${petit} text-prune underline`}>
              Voir l'email
            </Lien>
          )}
          {!lecture && g.envoyer && (
            <button
              type="button"
              aria-disabled={occupe}
              aria-label={`${g.envoyer === "send" ? "Envoyer" : "Réessayer"} ${nom}`}
              onClick={() => agir({ geste: "deliver", run: e.id }, nom)}
              className={`${petit} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              {g.envoyer === "send" ? "Envoyer" : "Réessayer"}
            </button>
          )}
          {!lecture &&
            g.decaler &&
            ([-1, 1] as const).map((jours) => (
              <button
                key={jours}
                type="button"
                aria-disabled={occupe}
                aria-label={`${jours < 0 ? "1 jour plus tôt" : "1 jour plus tard"} : ${nom}`}
                onClick={() => agir({ geste: "shift", run: e.id, jours }, nom)}
                className={`${petit} border border-encre/14 bg-white text-encre-douce aria-disabled:cursor-wait aria-disabled:opacity-70`}
              >
                {jours < 0 ? "1 jour plus tôt" : "1 jour plus tard"}
              </button>
            ))}
          {!lecture && (g.passer || g.retablir) && (
            <button
              type="button"
              aria-disabled={occupe}
              aria-label={`${g.passer ? "Passer" : "Rétablir"} ${nom}`}
              onClick={() => agir({ geste: g.passer ? "skip" : "restore", run: e.id }, nom)}
              className={`${petit} border border-encre/14 bg-white text-encre-douce aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              {g.passer ? "Passer" : "Rétablir"}
            </button>
          )}
        </div>
      )}
      <Refus message={refus} className="basis-full" />
    </li>
  );
}
