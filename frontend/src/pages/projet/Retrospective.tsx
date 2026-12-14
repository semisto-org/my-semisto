import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useRetrospective, useSaveRetrospective, type RetroFields, type RetrospectivePage, type RetroStep } from "../../api/projectRetrospectives";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { focus } from "../academy/CadreAcademy";
import { LoadState, useFeedback, type Feedback } from "../meetings/Common";
import { useAnnonceDArrivee, useFocusALArrivee } from "./annonceDArrivee";
import { Frame, lien, primaire, retrosPath, titre, useBoardId } from "./Retrospectives";
import { champ, etiquette, TextField, type Autosave } from "./retroFields";
import { Aar, Kiss, Timeline } from "./RetrospectiveSteps";
import { Decisions, Follow, Observations } from "./RetrospectiveClosing";
import { useDefilerVersLeHash } from "../../lib/defilerVersLeHash";
import { ArchiverEtCorbeille } from "./ArchiverEtCorbeille";
import { GestesDeLElement } from "./GestesDeLElement";
import { MeetingBoosts, MeetingComments } from "../meetings/MeetingThread";
import { retrospectiveKey, retrospectivesKey } from "../../api/projectRetrospectives";

// One retrospective, after v1 `retrospectives#show`: the guided session, one
// screen per step (`?step=`), the steps strip saying where we are and
// « Précédent / Suivant » moving the session along. Every field saves itself
// as it is written (v1 `retro-autosave`), through PATCH /recordings/:id.
// Under the session, as under every recording: the boosts, the comment thread
// and who is notified (the meeting's thread, on the retro's own page).

export const STEP_LABELS: Record<RetroStep, string> = {
  prep: "Préparation",
  observations: "Observations",
  timeline: "Timeline",
  aar: "After Action Review",
  kiss: "KISS",
  decisions: "Décisions",
  follow: "Suivi",
};
const NUMBERS: Partial<Record<RetroStep, number>> = { timeline: 1, aar: 2, kiss: 3, decisions: 4 };
export const stepLabel = (s: RetroStep) => (NUMBERS[s] ? `${NUMBERS[s]}. ${STEP_LABELS[s]}` : STEP_LABELS[s]);


export function Retrospective() {
  const { id, retroId } = useParams();
  const projectId = Number(id);
  const boardId = useBoardId();
  const query = useRetrospective(projectId, Number(retroId), boardId);
  const data = query.data;
  const { feedback, regions } = useFeedback();
  return (
    <Frame
      current={data?.retrospective.title ?? "Rétrospective"}
      steps={[
        { label: data?.project.name ?? "Projet", to: `/projets/${projectId}` },
        { label: data?.board.title ?? "Rétrospectives", to: retrosPath(projectId, boardId) },
      ]}
    >
      {regions}
      <LoadState query={query} what="Cette rétrospective">
        {data && <Session key={data.retrospective.id} data={data} feedback={feedback} />}
      </LoadState>
    </Frame>
  );
}

// ── Saving as one writes ──────────────────────────────────────────────────────

type SaveState = "idle" | "saving" | "saved" | "failed";

function useAutosave(data: RetrospectivePage, feedback: Feedback) {
  const save = useSaveRetrospective(data.project.id, data.retrospective.id, data.project.hub_id);
  const [state, setState] = useState<SaveState>("idle");
  const pending = useRef(new Map<string, RetroFields>());
  const timers = useRef(new Map<string, number>());
  useEffect(() => () => timers.current.forEach((t) => window.clearTimeout(t)), []);

  // `typing`: the save comes from a pause in typing. Its failure is said, but
  // does not take the focus out of the field being written; a field left or a
  // choice made fails with an alert that takes it.
  const flush = useCallback(
    (key: string, typing = false) => {
      window.clearTimeout(timers.current.get(key));
      timers.current.delete(key);
      const fields = pending.current.get(key);
      if (!fields) return;
      pending.current.delete(key);
      setState("saving");
      save.mutate(fields, {
        onSuccess: () => setState(pending.current.size > 0 ? "saving" : "saved"),
        onError: (e) => {
          // What was typed stays in the field; the next change saves it again.
          setState("failed");
          const text =
            e instanceof ApiError && e.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : ce champ n'a pas été enregistré."
              : "Ce champ n'a pas pu être enregistré. Ton texte est gardé : modifie-le ou quitte-le pour réessayer.";
          if (typing) feedback.announce(text);
          else feedback.refuse(text);
        },
      });
    },
    [save, feedback],
  );

  const autosave: Autosave = {
    queue: (key, fields) => {
      pending.current.set(key, fields);
      window.clearTimeout(timers.current.get(key));
      timers.current.set(key, window.setTimeout(() => flush(key, true), 800));
    },
    now: (key, fields) => {
      pending.current.set(key, fields);
      flush(key);
    },
    readOnly: !data.project.writable,
  };
  return { autosave, state };
}

// ── The session ───────────────────────────────────────────────────────────────

function Session({ data, feedback }: { data: RetrospectivePage; feedback: Feedback }) {
  const r = data.retrospective;
  const [search, setSearch] = useSearchParams();
  const asked = search.get("step") as RetroStep | null;
  const step: RetroStep = asked && r.steps.includes(asked) ? asked : r.steps[0]!;
  const index = r.steps.indexOf(step);
  const h1 = useRef<HTMLHeadingElement>(null);
  const stepHeading = useRef<HTMLHeadingElement>(null);
  const moved = useRef(false);
  const { autosave, state } = useAutosave(data, feedback);
  useAnnonceDArrivee(true, h1, feedback.announce);
  useFocusALArrivee(r.id, h1);
  // `retro_notes#show` de la v1 mène à `#retro_note_<id>` : le post-it de l'étape demandée.
  useDefilerVersLeHash(true);

  // A step reached by the strip or the pager puts the focus on its heading.
  useEffect(() => {
    if (!moved.current) return;
    moved.current = false;
    stepHeading.current?.focus();
  }, [step]);
  const go = (s: RetroStep) => {
    moved.current = true;
    const next = new URLSearchParams(search);
    next.set("step", s);
    setSearch(next);
  };
  const href = (s: RetroStep) => {
    const next = new URLSearchParams(search);
    next.set("step", s);
    return `?${next.toString()}`;
  };
  const previous = r.steps[index - 1];
  const following = r.steps[index + 1];

  return (
    <>
      <header className="flex flex-col gap-1">
        <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
          <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-prune">{r.kind_label}</span>
          <span className="text-sm text-texte-discret [overflow-wrap:anywhere]">
            Séance : {r.held_on_label ?? "date à fixer"} · Facilitation : {r.facilitator?.name ?? "à désigner"}
          </span>
          {!autosave.readOnly && (
            <span className="ml-auto text-sm text-texte-discret" data-testid="retro-save-state">
              {/* Only the outcome is announced; « Enregistrement… » is for the eye. */}
              {state === "saving" && <span aria-hidden="true">Enregistrement…</span>}
              <span role="status">{state === "failed" ? "Non enregistré" : state === "saved" ? "Enregistré" : ""}</span>
            </span>
          )}
        </div>
        <h1 ref={h1} tabIndex={-1} className={titre}>
          {r.title}
        </h1>
        {autosave.readOnly && <p className="m-0 text-sm text-encre-douce">Tu lis ce projet sans pouvoir y écrire : la rétro se lit, sans se modifier.</p>}
      </header>

      <nav aria-label="Étapes de la rétrospective" data-testid="retro-steps">
        <ol className="m-0 flex list-none flex-wrap gap-2 p-0">
          {r.steps.map((s, i) => (
            <li key={s}>
              <Link
                to={href(s)}
                onClick={(e) => {
                  e.preventDefault();
                  go(s);
                }}
                aria-current={s === step ? "step" : undefined}
                className={`inline-flex min-h-11 items-center rounded-full border px-3 text-sm font-semibold no-underline ${focus} ${
                  s === step
                    ? "border-prune bg-encre text-white"
                    : i < index
                      ? "border-prune/20 bg-tuile-lavande text-prune"
                      : "border-encre/10 bg-white text-encre-douce"
                }`}
              >
                {stepLabel(s)}
              </Link>
            </li>
          ))}
        </ol>
      </nav>

      <section aria-labelledby="retro-step-heading" className="flex min-w-0 flex-col gap-4 rounded-xl border border-encre/10 bg-white p-4 sm:p-5">
        <h2 id="retro-step-heading" ref={stepHeading} tabIndex={-1} className="m-0 text-xl font-extrabold text-encre outline-none">
          {stepLabel(step)}
        </h2>
        {step === "prep" ? (
          <Prep data={data} autosave={autosave} href={href} go={go} />
        ) : step === "timeline" ? (
          <Timeline data={data} autosave={autosave} feedback={feedback} />
        ) : step === "aar" ? (
          <Aar data={data} autosave={autosave} />
        ) : step === "kiss" ? (
          <Kiss data={data} feedback={feedback} />
        ) : step === "observations" ? (
          <Observations data={data} autosave={autosave} />
        ) : step === "decisions" ? (
          <Decisions data={data} feedback={feedback} />
        ) : (
          <Follow data={data} autosave={autosave} feedback={feedback} />
        )}
      </section>

      <nav aria-label="Avancer dans la rétrospective" className="flex flex-wrap items-center justify-between gap-3" data-testid="retro-pager">
        {previous ? (
          <Link
            to={href(previous)}
            onClick={(e) => {
              e.preventDefault();
              go(previous);
            }}
            className={lien}
          >
            <span aria-hidden="true">←&nbsp;</span>Précédent · {stepLabel(previous)}
          </Link>
        ) : (
          <span />
        )}
        <span className="text-sm text-texte-discret">
          Étape {index + 1} sur {r.steps.length}
        </span>
        {following ? (
          <Link
            to={href(following)}
            onClick={(e) => {
              e.preventDefault();
              go(following);
            }}
            className={`${primaire} no-underline`}
          >
            Suivant · {stepLabel(following)}
            <span aria-hidden="true">&nbsp;→</span>
          </Link>
        ) : (
          <span />
        )}
      </nav>

      <Thread data={data} feedback={feedback} />
    </>
  );
}

function Thread({ data, feedback }: { data: RetrospectivePage; feedback: Feedback }) {
  const r = data.retrospective;
  const place = { queryKey: retrospectiveKey(data.project.id, r.id), hubId: data.project.hub_id };
  return (
    <>
      <MeetingBoosts m={r} feedback={feedback} place={place} subject="la rétro" />
      <ArchiverEtCorbeille
        recordingId={r.id}
        hubId={data.project.hub_id}
        writable={data.project.writable}
        genre="rétrospective"
        feminin
        archive={null}
        page={retrospectiveKey(data.project.id, r.id)}
        listes={[retrospectivesKey(data.project.id)]}
        sortie={retrosPath(data.project.id, data.board.id)}
        annoncer={feedback.announce}
      />
      <GestesDeLElement recordingId={r.id} hubId={data.project.hub_id} annoncer={feedback.announce} nom="cette rétrospective" />
      <MeetingComments m={r} feedback={feedback} place={place} />
    </>
  );
}

// ── Préparation ───────────────────────────────────────────────────────────────

const SHEET_ROWS: [string, string][] = [
  ["client", "Projet / client"],
  ["client_type", "Type de client (commune, école, particulier, entreprise)"],
  ["dates", "Dates (début → remise)"],
  ["hours", "Heures de travail"],
  ["budget", "Budget facturé (€)"],
  ["deliverables", "Livrables"],
  ["team", "Équipe projet"],
];
const AGENDA: [RetroStep, number][] = [
  ["timeline", 20],
  ["aar", 30],
  ["kiss", 30],
  ["decisions", 10],
];

function Sub({ children }: { children: ReactNode }) {
  return <h3 className="m-0 mt-2 text-base font-extrabold text-encre">{children}</h3>;
}

function Prep({ data, autosave, href, go }: { data: RetrospectivePage; autosave: Autosave; href: (s: RetroStep) => string; go: (s: RetroStep) => void }) {
  const r = data.retrospective;
  const [facilitator, setFacilitator] = useState(r.facilitator ? String(r.facilitator.id) : "");
  const [title, setTitle] = useState(r.title);
  // Each refusal has its number: the same refusal, repeated, is said again.
  const [titleError, setTitleError] = useState(0);
  // The facilitator offered: the project's people, and the one already chosen
  // even if they left the project since.
  const people = [...data.members];
  if (r.facilitator && !people.some((m) => m.id === r.facilitator!.id)) people.push(r.facilitator);

  return (
    <>
      <p className="m-0 max-w-3xl text-encre-douce">
        Une séance de 1 h 30, 1 à 2 semaines après la remise, avec toute l'équipe projet. On comprend d'abord ce qui s'est passé, puis on décide ; on
        termine avec 3 tâches maximum.
      </p>
      <div className="grid min-w-0 gap-4 lg:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-2 text-[15px] text-encre-douce">
          <Sub>Mode d'emploi</Sub>
          <p className="m-0">Qui : toutes les personnes qui ont travaillé sur le projet (stagiaires compris).</p>
          <p className="m-0">Matériel : post-it de 3 couleurs, un grand mur ou un tableau, cette page ouverte.</p>
          <Sub>Règles de la séance</Sub>
          <ul className="m-0 list-disc pl-5">
            <li>On parle des faits et du process, pas des personnes.</li>
            <li>Chacun·e écrit en silence avant de partager : les plus discret·es s'expriment aussi.</li>
            <li>Tout ce qui est dit reste dans l'équipe ; seules les tâches et les leçons sont partagées.</li>
          </ul>
        </div>
        <div className="min-w-0">
          <Sub>Déroulé</Sub>
          <ol className="m-0 mt-2 list-none p-0">
            {AGENDA.map(([s, min]) => (
              <li key={s} className="flex items-center justify-between gap-2 border-b border-encre/7">
                <Link
                  to={href(s)}
                  onClick={(e) => {
                    e.preventDefault();
                    go(s);
                  }}
                  className={lien}
                >
                  {stepLabel(s)}
                </Link>
                <span className="text-sm text-texte-discret">{min} min</span>
              </li>
            ))}
          </ol>
        </div>
      </div>

      <div className="grid min-w-0 gap-3 sm:grid-cols-3">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="retro-title" className={etiquette}>
            Titre de la rétro
          </label>
          <input
            id="retro-title"
            value={title}
            readOnly={autosave.readOnly}
            aria-invalid={titleError > 0 || undefined}
            aria-describedby={titleError > 0 ? "retro-title-error" : undefined}
            onChange={(e) => {
              setTitle(e.target.value);
              setTitleError(0);
              if (e.target.value.trim()) autosave.queue("title", { title: e.target.value.trim() });
            }}
            onBlur={() => {
              if (!title.trim()) setTitleError((n) => n + 1);
              else if (title.trim() !== r.title) autosave.now("title", { title: title.trim() });
            }}
            className={`${champ} min-h-11`}
          />
          {titleError > 0 && (
            <p key={titleError} id="retro-title-error" role="alert" className="m-0 text-sm font-bold text-alerte">
              Une rétro garde un titre : celui d'avant reste enregistré.
            </p>
          )}
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="retro-held-on" className={etiquette}>
            Date de la séance
          </label>
          <input
            id="retro-held-on"
            type="date"
            defaultValue={r.held_on ?? ""}
            readOnly={autosave.readOnly}
            onChange={(e) => autosave.now("held_on", { held_on: e.target.value })}
            className={`${champ} min-h-11`}
          />
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <span className={etiquette} aria-hidden="true">
            Facilitateur·rice
          </span>
          {autosave.readOnly ? (
            <p className="m-0 min-h-11 py-2 text-[15px] text-encre">{r.facilitator?.name ?? "À désigner"}</p>
          ) : (
            <ListeCherchable
              etiquette="Facilitateur·rice"
              inputId="retro-facilitator"
              options={[{ valeur: "", libelle: "À désigner" }, ...people.map((m) => ({ valeur: String(m.id), libelle: m.name }))]}
              valeur={facilitator}
              onChoisir={(v) => {
                setFacilitator(v);
                autosave.now("facilitator_id", { facilitator_id: v ? Number(v) : "" });
              }}
              testId="retro-facilitator"
            />
          )}
        </div>
      </div>

      <Sub>Fiche projet</Sub>
      <p className="m-0 text-sm text-encre-douce">
        À remplir par la ou le Project Manager avant la séance : ce sont les faits sur lesquels l'équipe s'appuie. My Semisto a prérempli ce qu'il
        sait du projet.
      </p>
      <div className="flex min-w-0 flex-col gap-3" data-testid="retro-sheet">
        {SHEET_ROWS.map(([row, label]) => (
          <fieldset key={row} className="m-0 grid min-w-0 gap-2 border-0 border-b border-encre/7 p-0 pb-3 sm:grid-cols-2">
            <legend className="mb-1 p-0 text-[15px] font-semibold text-encre [overflow-wrap:anywhere]">{label}</legend>
            {(["planned", "actual"] as const).map((col) => (
              <TextField
                key={col}
                id={`retro-sheet-${row}-${col}`}
                label={col === "planned" ? "Prévu" : "Réel"}
                value={r.project_sheet[row]?.[col] ?? ""}
                context={label}
                rows={2}
                field={(v) => ({ project_sheet: { [row]: { [col]: v } } })}
                autosave={autosave}
              />
            ))}
          </fieldset>
        ))}
      </div>

      <Sub>Feedback client</Sub>
      <p className="m-0 text-sm text-encre-douce">Le résumé du formulaire de feedback.</p>
      <div className="grid min-w-0 gap-3 lg:grid-cols-3">
        <TextField id="retro-client-rating" label="Note globale" value={r.client_rating} field={(v) => ({ client_rating: v })} autosave={autosave} />
        <TextField id="retro-client-liked" label="Ce qu'il a apprécié" value={r.client_liked} rows={3} field={(v) => ({ client_liked: v })} autosave={autosave} />
        <TextField
          id="retro-client-wished"
          label="Ce qu'il aurait voulu différemment"
          value={r.client_wished}
          rows={3}
          field={(v) => ({ client_wished: v })}
          autosave={autosave}
        />
      </div>
    </>
  );
}
