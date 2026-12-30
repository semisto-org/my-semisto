import { useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useAddNote, useTrashNote, useVote, type RetroNote, type RetrospectivePage } from "../../api/projectRetrospectives";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { useRefocus, type Feedback } from "../meetings/Common";
import { fieldClass, TextField, type Autosave } from "./retroFields";

// Steps 1 to 3 of the retro, after the v1 partials `_timeline`, `_aar` and
// `_kiss`: the sticky notes (green and red on the timeline, Keep / Improve /
// Start / Stop in KISS, the KISS ones voted for with three tokens each), and
// the grid of the After Action Review. Every field saves itself as it is
// written; the notes go through POST /recordings, DELETE /recordings/:id and
// PATCH /recordings/:id (`voted`).

const secondaryClass = `${buttonClass} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;
const underClass = "m-0 text-base font-extrabold";

type StepProps = { data: RetrospectivePage; autosave: Autosave; feedback: Feedback };

function refusal(e: unknown, fallback: string) {
  if (e instanceof ApiError && e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire : la rétro ne se change pas d'ici.";
  if (e instanceof ApiError && e.status === 404) return "Ce post-it n'est plus là : la page vient d'être relue.";
  return fallback;
}

function Intro({ children, minutes }: { children: string; minutes: number }) {
  return (
    <p className="m-0 max-w-3xl text-encre-douce">
      <span className="mr-2 inline-block rounded-full bg-tuile-lavande px-2 py-0.5 text-sm font-semibold text-encre-douce">{minutes} min</span>
      {children}
    </p>
  );
}

// ── A column of sticky notes ──────────────────────────────────────────────────

const TINTS: Record<string, string> = {
  high: "border-ton-succes/20 bg-tuile-pousse",
  low: "border-alerte/20 bg-tuile-rose",
};

function Column({ data, kind, label, tone, feedback, vote }: { data: RetrospectivePage; kind: string; label: string; tone: string; feedback: Feedback; vote?: boolean }) {
  const r = data.retrospective;
  const writable = data.project.writable;
  const add = useAddNote(data.project.id, r.id, data.project.hub_id);
  const trash = useTrashNote(data.project.id, r.id, data.project.hub_id);
  const voting = useVote(data.project.id, r.id, data.project.hub_id);
  const refocus = useRefocus();
  const [text, setText] = useState("");
  // Each refusal has its number: the same refusal, repeated, is said again.
  const [empty, setEmpty] = useState(0);
  const field = `retro-note-${kind}`;
  const notes = r.notes.filter((n) => n.kind === kind);
  // KISS: the most voted first, as v1 sorts them; the timeline in the order written.
  if (vote) notes.sort((a, b) => b.votes_count - a.votes_count || a.id - b.id);

  const stick = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    const t = text.trim();
    if (!t) {
      setEmpty((n) => n + 1);
      refocus(field);
      return;
    }
    add.mutate(
      { kind, text: t },
      {
        onSuccess: () => {
          setText("");
          feedback.announce(`Post-it collé dans « ${label} ».`);
          refocus(field);
        },
        onError: (x) => feedback.refuse(refusal(x, "Le post-it n'a pas pu être collé. Ton texte est gardé : réessaie dans un instant.")),
      },
    );
  };

  const remove = (n: RetroNote) => {
    if (trash.isPending) return;
    trash.mutate(n.id, {
      onSuccess: () => {
        feedback.announce(`Le post-it « ${n.text} » est dans la corbeille du projet.`);
        refocus(field);
      },
      onError: (x) => feedback.refuse(refusal(x, "Le post-it n'a pas pu être retiré. Réessaie dans un instant.")),
    });
  };

  const toggle = (n: RetroNote) => {
    if (voting.isPending) return;
    if (!n.voted && r.votes_left <= 0) {
      feedback.refuse(`Tu as déjà posé tes ${r.votes_per_person} gommettes : retire-en une pour voter ailleurs.`);
      return;
    }
    voting.mutate(
      { id: n.id, voted: !n.voted },
      {
        onSuccess: () => {
          const left = r.votes_left + (n.voted ? 1 : -1);
          feedback.announce(`${n.voted ? "Vote retiré" : "Vote posé"} pour « ${n.text} ». ${votesLeft(left)}`);
          refocus(`retro-vote-${n.id}`);
        },
        onError: (x) =>
          feedback.refuse(
            x instanceof ApiError && x.code === "invalid"
              ? `Tu as déjà posé tes ${r.votes_per_person} gommettes : retire-en une pour voter ailleurs.`
              : refusal(x, "Le vote n'a pas pu être enregistré. Réessaie dans un instant."),
          ),
      },
    );
  };

  return (
    <section aria-labelledby={`${field}-heading`} className="flex min-w-0 flex-col gap-2 rounded-lg bg-fond-vide p-3" data-testid={`retro-column-${kind}`}>
      <h3 id={`${field}-heading`} className={`${underClass} ${tone}`}>
        {label}
      </h3>
      {notes.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucun post-it.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {notes.map((n) => (
            <li key={n.id} id={`retro_note_${n.id}`} className={`scroll-mt-4 flex min-w-0 flex-col gap-1 rounded-md border px-3 py-2 shadow-sm ${TINTS[kind] ?? "border-alerte-bg bg-alerte-bg"}`} data-testid="retro-note">
              <p className="m-0 whitespace-pre-line text-[15px] text-encre [overflow-wrap:anywhere]">{n.text}</p>
              <div className="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1 text-sm text-encre-douce">
                <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">{n.author ?? "Quelqu'un"}</span>
                {vote &&
                  (writable ? (
                    <button
                      type="button"
                      data-focus={`retro-vote-${n.id}`}
                      aria-pressed={n.voted}
                      aria-disabled={voting.isPending || (!n.voted && r.votes_left <= 0) || undefined}
                      onClick={() => toggle(n)}
                      className={`inline-flex min-h-11 min-w-11 items-center justify-center gap-1 rounded-full px-3 font-semibold ${focus} ${
                        n.voted ? "bg-encre text-white" : "bg-white text-encre ring-1 ring-inset ring-encre/14"
                      } aria-disabled:opacity-60`}
                    >
                      <span aria-hidden="true">●</span> {n.votes_count}{" "}
                      <span className="sr-only">
                        vote{n.votes_count > 1 ? "s" : ""} pour « {n.text} »
                      </span>
                    </button>
                  ) : (
                    n.votes_count > 0 && (
                      <span className="font-semibold text-encre">
                        {n.votes_count} vote{n.votes_count > 1 ? "s" : ""}
                      </span>
                    )
                  ))}
                {writable && (
                  <button
                    type="button"
                    aria-label={`Retirer le post-it « ${n.text} »`}
                    aria-disabled={trash.isPending || undefined}
                    onClick={() => remove(n)}
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-full text-texte-discret hover:bg-white/70 hover:text-encre ${focus}`}
                  >
                    <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2">
                      <path d="M6 6l12 12M18 6 6 18" />
                    </svg>
                  </button>
                )}
              </div>
            </li>
          ))}
        </ul>
      )}
      {writable && (
        <form onSubmit={stick} noValidate className="flex min-w-0 flex-col gap-1">
          <label htmlFor={field} className="sr-only">
            Nouveau post-it : {label}
          </label>
          <div className="flex min-w-0 gap-2">
            <input
              id={field}
              data-focus={field}
              value={text}
              autoComplete="off"
              placeholder="Écrire un post-it…"
              aria-invalid={empty > 0 || undefined}
              aria-describedby={empty > 0 ? `${field}-error` : undefined}
              onChange={(e) => {
                setText(e.target.value);
                setEmpty(0);
              }}
              className={`${fieldClass} min-h-11 flex-1`}
            />
            <button type="submit" aria-disabled={add.isPending || undefined} className={`${secondaryClass} shrink-0 px-3`}>
              Coller
            </button>
          </div>
          {empty > 0 && (
            <p key={empty} id={`${field}-error`} role="alert" className="m-0 text-sm font-bold text-alerte">
              Écris le post-it avant de le coller.
            </p>
          )}
        </form>
      )}
    </section>
  );
}

const votesLeft = (n: number) => (n <= 0 ? "Tes gommettes sont toutes posées." : `Il te reste ${n} gommette${n > 1 ? "s" : ""}.`);

// ── 1. Timeline ───────────────────────────────────────────────────────────────

export function Timeline({ data, autosave, feedback }: StepProps) {
  const r = data.retrospective;
  return (
    <>
      <Intro minutes={20}>On reconstitue le projet de la première prise de contact à la remise, pour que tout le monde reparte des mêmes faits.</Intro>
      <ol className="m-0 max-w-3xl list-decimal pl-5 text-[15px] text-encre-douce">
        <li>
          Tracer une ligne du temps avec les grandes phases : premier contact, visite de terrain, analyse du site, esquisse, présentation client, design
          final, remise.
        </li>
        <li>En silence (5 min), chacun·e colle des post-its : vert pour un moment fort, rouge pour un moment difficile.</li>
        <li>Tour de table (15 min) : chacun·e commente ses post-its en une phrase. On repère les moments où plusieurs post-its rouges se regroupent.</li>
      </ol>
      <div className="grid min-w-0 gap-4 md:grid-cols-2">
        <Column data={data} kind="high" label="Moments forts" tone="text-ton-succes" feedback={feedback} />
        <Column data={data} kind="low" label="Moments difficiles" tone="text-ton-attention" feedback={feedback} />
      </div>
      <div className="grid min-w-0 gap-3 md:grid-cols-2">
        <TextField id="retro-key-moments" label="Les 2 ou 3 moments clés du projet" value={r.key_moments} rows={4} field={(v) => ({ key_moments: v })} autosave={autosave} />
        <TextField id="retro-tensions" label="Les zones de tension" value={r.tensions} rows={4} field={(v) => ({ tensions: v })} autosave={autosave} />
      </div>
    </>
  );
}

// ── 2. After Action Review ────────────────────────────────────────────────────

const AXES: [string, string][] = [
  ["time_budget", "Temps et budget"],
  ["expectations", "Attentes client vs livré"],
  ["quality", "Qualité du travail (terrain, palette végétale, phasage)"],
  ["collaboration", "Collaboration dans l'équipe"],
];
const AAR_COLUMNS: [string, string][] = [
  ["planned", "Qu'est-ce qui était prévu ?"],
  ["happened", "Qu'est-ce qui s'est passé ?"],
  ["why", "Pourquoi l'écart ?"],
  ["lesson", "Que retient-on ?"],
];

export function Aar({ data, autosave }: Omit<StepProps, "feedback">) {
  const r = data.retrospective;
  return (
    <>
      <Intro minutes={30}>
        On compare le prévu et le réel sur quatre axes, en partant de la fiche projet. L'objectif est de comprendre pourquoi il y a eu un écart, pas de
        chercher un·e coupable.
      </Intro>
      <div className="flex min-w-0 flex-col gap-4" data-testid="retro-aar">
        {AXES.map(([axis, label]) => (
          <fieldset key={axis} className="m-0 grid min-w-0 gap-3 border-0 border-b border-encre/7 p-0 pb-4 sm:grid-cols-2 xl:grid-cols-4">
            <legend className="mb-2 p-0 text-base font-extrabold text-encre [overflow-wrap:anywhere]">{label}</legend>
            {AAR_COLUMNS.map(([col, question]) => (
              <TextField
                key={col}
                id={`retro-aar-${axis}-${col}`}
                context={label}
                label={question}
                value={r.aar[axis]?.[col] ?? ""}
                rows={3}
                field={(v) => ({ aar: { [axis]: { [col]: v } } })}
                autosave={autosave}
              />
            ))}
          </fieldset>
        ))}
      </div>
      <h3 className={`${underClass} text-encre`}>Questions pour creuser</h3>
      <ul className="m-0 list-disc pl-5 text-[15px] text-encre-douce">
        <li>Qu'est-ce qu'on a sous-estimé dès le devis ?</li>
        <li>À quel moment aurait-on pu voir le problème venir ?</li>
        <li>Qu'est-ce que le client a compris différemment de nous ?</li>
      </ul>
    </>
  );
}

// ── 3. KISS ───────────────────────────────────────────────────────────────────

const KISS: [string, string][] = [
  ["keep", "Keep : on garde"],
  ["improve", "Improve : on améliore"],
  ["start", "Start : on commence"],
  ["stop", "Stop : on arrête"],
];

export function Kiss({ data, feedback }: Omit<StepProps, "autosave">) {
  const r = data.retrospective;
  return (
    <>
      <Intro minutes={30}>
        On transforme ce qu'on a compris en pistes concrètes. Chacun·e écrit en silence (10 min), puis on regroupe les post-its similaires et on en
        discute (20 min).
      </Intro>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p className="m-0 text-sm text-encre-douce">
          Astuce : chaque piste commence par un verbe (« Faire valider la palette végétale avant le design final ») pour être directement actionnable.
        </p>
        {data.project.writable && (
          <p className="m-0 rounded-full bg-tuile-lavande px-3 py-1 text-sm font-semibold text-prune" data-testid="retro-votes-left">
            {votesLeft(r.votes_left)}
          </p>
        )}
      </div>
      <div className="grid min-w-0 gap-3 md:grid-cols-2 xl:grid-cols-4">
        {KISS.map(([kind, label]) => (
          <Column key={kind} data={data} kind={kind} label={label} tone="text-encre" feedback={feedback} vote />
        ))}
      </div>
    </>
  );
}
