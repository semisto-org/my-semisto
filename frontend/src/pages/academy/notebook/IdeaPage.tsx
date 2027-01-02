import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useNavigate, useParams } from "react-router";
import { Link } from "react-router";
import { useIdeaCard, useIdeaGesture, useIdeas, type IdeaCard, type IdeaWriting, type Moment, type Question } from "../../../api/academyIdeas";
import { sendFile } from "../../../api/directUpload";
import { shortHour } from "../../../lib/program";
import { Avatar } from "../../../ui/Avatar";
import { Icon } from "../../../ui/Icon";
import { Modal } from "../../../ui/Modal";
import { RichText } from "../../../components/RichText";
import { DocumentEditor } from "../../messaging/RichEditor";
import { AppLink, card, createButton, focus, useLens } from "../AcademyLayout";
import { MultipleSearchField, SearchField } from "../newSession/SearchField";
import { CalculationBlock } from "../PriceCalculation";
import type { Act } from "../PriceShared";
import {
  ConfirmDialog, dark, inputClass, labelClass, messageOf, NotebookScreen, plain, plural, questionTitle, QUESTIONS, quiet, Refusal, screenTitle, SevenBar, StartButton, textLink,
} from "./parts";

// The card of an idea (Michael, 2027-01-02): seven questions, the next one open, each
// saved on its own. What is answered feeds the session created from here; what is
// missing prevents nothing. The notes stay beside, as they were written.
export function IdeaPage() {
  const id = Number(useParams().id);
  const lens = useLens();
  const query = useIdeaCard(id, lens === true);
  return (
    <NotebookScreen trail={[{ label: "Idées", to: "/academy/ideas" }, { label: query.data?.idea.title ?? "Idée" }]} lens={lens} query={query}>
      {query.data && <Card key={id} d={query.data} />}
    </NotebookScreen>
  );
}

const DAYS = ["", "une journée", "deux jours", "trois jours", "quatre jours", "cinq jours", "six jours", "sept jours"];
const duration = (n: number) => DAYS[n] ?? `${n} jours`;
const capital = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
export const euros = (cents: number) =>
  (cents / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: cents % 100 === 0 ? 0 : 2 });

function missingText(missing: Question[]): string {
  const names = QUESTIONS.filter((q) => missing.includes(q.key)).map((q) => q.missing);
  if (names.length === 0) return "Les sept réponses sont là.";
  if (names.length > 3) return `Il reste ${names.length} questions.`;
  return `Il manque ${names.length > 1 ? `${names.slice(0, -1).join(", ")} et ${names.at(-1)}` : names[0]}.`;
}

function Card({ d }: { d: IdeaCard }) {
  const { idea } = d;
  const gesture = useIdeaGesture();
  const [open, setOpen] = useState<Question | null>(idea.missing[0] ?? null);
  const [pricing, setPricing] = useState(false);
  const [dialog, setDialog] = useState<"edit" | "delete" | null>(null);
  const [said, setSaid] = useState("");
  const navigate = useNavigate();
  const heading = useRef<HTMLHeadingElement>(null);

  // Each answer is saved on its own; then the next unanswered question opens.
  const answer = (question: Question, body: IdeaWriting) => {
    if (gesture.isPending) return;
    gesture.mutate(
      { gesture: "write", id: idea.id, body },
      {
        onSuccess: () => {
          const order = QUESTIONS.map((q) => q.key);
          const waiting = order.filter((q) => q !== question && idea.missing.includes(q));
          const next = waiting.find((q) => order.indexOf(q) > order.indexOf(question)) ?? waiting[0] ?? null;
          setOpen(next);
          setPricing(false);
          setSaid("Réponse enregistrée.");
          requestAnimationFrame(() => document.getElementById(`question-${next ?? question}`)?.focus());
        },
      },
    );
  };
  const ask = (question: Question) => {
    gesture.reset();
    setSaid("");
    if (question === "price") setPricing(true);
    else setOpen(question);
  };
  const shared = { d, answer, busy: gesture.isPending, error: gesture.error, close: () => { gesture.reset(); setOpen(null); } };
  const stage = (body: IdeaWriting, message: string) => gesture.mutate({ gesture: "write", id: idea.id, body }, { onSuccess: () => { setSaid(message); heading.current?.focus(); } });

  return (
    <>
      <header className="flex items-start justify-between gap-4">
        <div className="flex min-w-0 flex-1 flex-col gap-1.5">
          <h1 ref={heading} tabIndex={-1} className={screenTitle}>
            {idea.title}
          </h1>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
            <span className="text-[17px] text-texte-discret">{idea.type ? `${idea.type.name}, ${duration(idea.duration_days)}` : capital(duration(idea.duration_days))}</span>
            {idea.owner && (
              <span className="inline-flex items-center gap-2 text-[15px] font-bold text-encre-douce">
                <Avatar name={idea.owner.name} size={26} />
                Portée par {idea.owner.first_name}
              </span>
            )}
          </div>
        </div>
        <button type="button" aria-haspopup="dialog" onClick={() => { gesture.reset(); setDialog("edit"); }} className={plain}>
          Modifier
        </button>
      </header>
      <p role="status" className="sr-only">
        {said}
      </p>

      <div className="grid gap-[18px] lg:grid-cols-[minmax(0,1fr)_320px] lg:grid-rows-[auto_1fr] lg:gap-x-[22px]">
        <section aria-labelledby="idea-ready" className={`${card} flex h-fit min-w-0 flex-col gap-3 px-[22px] py-5 lg:col-start-2 lg:row-start-1`}>
          <h2 id="idea-ready" className="m-0 text-xl font-black text-encre">
            Prête à {idea.answered.length} sur 7
          </h2>
          <SevenBar count={idea.answered.length} />
          <p className="m-0 text-[15px] text-encre-douce">{missingText(idea.missing)}</p>
          <Link to={`/academy/ideas/${idea.id}/create`} className={`${createButton} min-h-11!`}>
            {d.sessions.length > 0 ? "Refaire l'activité" : "Créer l'activité"}
          </Link>
          {idea.missing.length > 0 && <p className="m-0 text-sm text-texte-discret">Tu peux la créer maintenant et compléter après.</p>}
          {idea.stage === "reserve" && <StartHere idea={idea} />}
        </section>

        <div className="flex min-w-0 flex-col gap-3.5 lg:col-start-1 lg:row-span-2 lg:row-start-1">
          <Venue {...shared} state={open === "venue" ? "open" : "closed"} ask={() => ask("venue")} />
          <Period {...shared} state={open === "period" ? "open" : "closed"} ask={() => ask("period")} />
          <Words {...shared} question="audience" state={open === "audience" ? "open" : "closed"} ask={() => ask("audience")} />
          <Words {...shared} question="takeaways" state={open === "takeaways" ? "open" : "closed"} ask={() => ask("takeaways")} />
          <Program {...shared} state={open === "program" ? "open" : "closed"} ask={() => ask("program")} />
          <Facilitators {...shared} state={open === "facilitators" ? "open" : "closed"} ask={() => ask("facilitators")} />
          <Price d={d} active={open === "price"} ask={() => ask("price")} />
        </div>

        <div className="flex min-w-0 flex-col gap-[18px] lg:col-start-2 lg:row-start-2">
          <Interested d={d} />
          {d.sessions.length > 0 && (
            <section aria-labelledby="idea-sessions" className={`${card} flex flex-col gap-1 px-[22px] py-5`}>
              <h2 id="idea-sessions" className="m-0 text-lg font-black text-encre">
                Devenue une activité
              </h2>
              {d.sessions.map((s) => (
                <AppLink key={s.id} url={s.url} className={textLink}>
                  {s.starts_on ? `Session du ${day(s.starts_on)}` : s.name}
                </AppLink>
              ))}
            </section>
          )}
          <Notes d={d} />
          <div className="flex flex-wrap gap-x-5">
            {(idea.stage === "in_progress" || idea.stage === "set_aside") && (
              <button type="button" onClick={() => stage({ stage: "reserve" }, "L'idée est en réserve.")} className={textLink}>
                Remettre en réserve
              </button>
            )}
            <button type="button" aria-haspopup="dialog" onClick={() => { gesture.reset(); setDialog("delete"); }} className={`${textLink} text-alerte!`}>
              Supprimer l'idée
            </button>
          </div>
        </div>
      </div>

      {pricing && <Pricing d={d} busy={gesture.isPending} error={gesture.error} onSave={(fields) => answer("price", { price_estimate: fields })} onClose={() => setPricing(false)} />}
      {dialog === "edit" && <Edit d={d} onClose={() => setDialog(null)} />}
      {dialog === "delete" && (
        <ConfirmDialog
          danger
          title="Supprimer cette idée ?"
          text={`« ${idea.title} » et ses réponses quittent le carnet pour de bon.`}
          confirm="Supprimer"
          busy={gesture.isPending}
          error={gesture.error}
          onClose={() => setDialog(null)}
          onConfirm={() => gesture.mutate({ gesture: "delete", id: idea.id }, { onSuccess: () => navigate("/academy/ideas", { state: { announcement: `« ${idea.title} » est supprimée.` } }) })}
        />
      )}
    </>
  );
}

const day = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`)).replace(/^1 /, "1er ");

// « Ça intéresse qui ? »: the way to the interest test, or what it gathered.
function Interested({ d }: { d: IdeaCard }) {
  const { interest, idea } = d;
  const to = `/academy/ideas/${idea.id}/interest`;
  return (
    <section aria-labelledby="idea-interest" className={`${card} flex flex-col gap-1 px-[22px] py-5`}>
      <h2 id="idea-interest" className="m-0 text-lg font-black text-encre">
        Ça intéresse qui ?
      </h2>
      {interest ? (
        interest.total > 0 ? (
          <p className="m-0 flex items-center gap-3">
            <span className="text-[34px] font-black leading-tight text-encre">{interest.total}</span>
            <span className="text-[15px] text-encre-douce">{`${interest.total > 1 ? "personnes" : "personne"} ${interest.to_notify === interest.total ? "à prévenir si elle se fait" : interest.total > 1 ? "intéressées" : "intéressée"}`}</span>
          </p>
        ) : (
          <p className="m-0 text-[15px] text-encre-douce">{interest.open ? "Le test est ouvert, pas encore de réponse." : "Le test est clos, sans réponse."}</p>
        )
      ) : (
        <p className="m-0 text-[15px] text-encre-douce">Une question publique pour savoir qui viendrait, quand et à quel prix.</p>
      )}
      <Link to={to} className={`${textLink} self-start`}>
        {!interest ? "Tester l'envie" : interest.total > 0 ? "Voir les réponses" : "Ouvrir le test"}
      </Link>
    </section>
  );
}

function StartHere({ idea }: { idea: IdeaCard["idea"] }) {
  const list = useIdeas(new URLSearchParams());
  if (!list.data) return null;
  return (
    <StartButton idea={idea} current={list.data.in_progress} max={list.data.max_in_progress}>
      Mettre en chantier
    </StartButton>
  );
}

// ── A question ───────────────────────────────────────────────────────────────

type Shared = { d: IdeaCard; answer: (q: Question, body: IdeaWriting) => void; busy: boolean; error: unknown; close: () => void; state: "open" | "closed"; ask: () => void };

function QuestionCard({ question, d, active, action, onAction, children }: { question: Question; d: IdeaCard; active: boolean; action: string | null; onAction: () => void; children?: ReactNode }) {
  const done = d.idea.answered.includes(question);
  const title = questionTitle(question, d.idea.duration_days);
  return (
    <section
      aria-labelledby={`question-${question}`}
      data-testid={`question-${question}`}
      className={`flex min-w-0 gap-3.5 rounded-[20px] bg-white px-[18px] pb-5 pt-[18px] shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)] sm:px-[22px] ${active ? "outline-2 outline-prune" : ""}`}
    >
      <span className={`flex size-7 flex-none items-center justify-center rounded-full ${done ? "bg-vert-action text-white" : "border-2 border-prune bg-white"}`}>
        {done && <Icon name="check" size={15} />}
        <span className="sr-only">{done ? "Répondue" : "À répondre"}</span>
      </span>
      <div className="flex min-w-0 flex-1 flex-col gap-2.5">
        <div className="flex min-h-7 items-start justify-between gap-3">
          <h2 id={`question-${question}`} tabIndex={-1} className="m-0 text-lg font-black leading-7 text-encre focus:outline-none">
            {title}
          </h2>
          {action && (
            <button type="button" onClick={onAction} className={`${textLink} -my-2 flex-none`}>
              {action}
              <span className="sr-only"> : {title}</span>
            </button>
          )}
        </div>
        {children}
      </div>
    </section>
  );
}

const verb = (d: IdeaCard, q: Question, state: "open" | "closed") => (state === "open" ? null : d.idea.answered.includes(q) ? "Modifier" : "Répondre");

function Save({ busy, error, close, onSave }: { busy: boolean; error: unknown; close: () => void; onSave?: () => void }) {
  return (
    <>
      <Refusal error={error} />
      <div className="flex flex-wrap items-center gap-2">
        <button type={onSave ? "button" : "submit"} onClick={onSave} aria-disabled={busy} className={dark}>
          {busy ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={close} className={quiet}>
          Annuler
        </button>
      </div>
    </>
  );
}

function Venue({ d, answer, busy, error, close, state, ask }: Shared) {
  const { idea, choices } = d;
  const suggested = choices.venues.filter((v) => v.suggested);
  const [searching, setSearching] = useState(false);
  const search = searching || suggested.length === 0;
  const choose = (id: number | null) => id !== idea.venue?.id && !busy && answer("venue", { training_location_id: id });
  const why = (v: (typeof suggested)[number]) =>
    [v.suits ? "Convient à ce type" : null, v.sessions > 0 ? plural(v.sessions, "activité déjà organisée", "activités déjà organisées") : null].filter(Boolean).join(", ");
  return (
    <QuestionCard question="venue" d={d} active={state === "open"} action={verb(d, "venue", state)} onAction={ask}>
      {state === "closed" ? (
        idea.venue && <p className="m-0 text-base text-encre-douce">{[idea.venue.name, idea.venue.town].filter(Boolean).join(", ")}</p>
      ) : (
        <>
          {suggested.length > 0 && (
            <>
              <p className="m-0 text-[15px] text-encre-douce">{idea.type && suggested.some((v) => v.suits) ? `Dans ton annuaire, pour «\u00a0${idea.type.name}\u00a0»\u00a0:` : "Les lieux où l'Academy va le plus souvent\u00a0:"}</p>
              <div className="grid gap-2.5 sm:grid-cols-3">
                {suggested.map((v) => {
                  const chosen = v.id === idea.venue?.id;
                  return (
                    <button
                      key={v.id}
                      type="button"
                      aria-pressed={chosen}
                      aria-disabled={busy}
                      onClick={() => choose(v.id)}
                      className={`flex min-w-0 flex-col justify-start gap-px rounded-[14px] px-3.5 py-3 text-left ${chosen ? "border-2 border-prune bg-[#f3f1fa]" : "border border-filet-champ bg-white hover:bg-survol-liste"} ${focus}`}
                    >
                      <span className="text-base font-bold text-encre [overflow-wrap:anywhere]">{v.name}</span>
                      {v.town && <span className="text-sm text-texte-discret">{v.town}</span>}
                      <span className="text-sm text-encre-douce">{why(v)}</span>
                    </button>
                  );
                })}
              </div>
            </>
          )}
          {search ? (
            <SearchField label="Chercher dans l'annuaire" options={choices.venues.map((v) => ({ id: v.id, label: v.name, detail: v.town }))} value={idea.venue?.id ?? null} onChange={choose} empty={idea.venue ? "Pas encore de lieu" : undefined} none="Aucun lieu trouvé." />
          ) : null}
          <Refusal error={error} />
          <div className="flex flex-wrap gap-x-5">
            {!search && (
              <button type="button" onClick={() => setSearching(true)} className={textLink}>
                Chercher un autre lieu
              </button>
            )}
            {idea.venue && (
              <button type="button" onClick={close} className={quiet}>
                Fermer
              </button>
            )}
          </div>
        </>
      )}
    </QuestionCard>
  );
}

function Period({ d, answer, busy, error, close, state, ask }: Shared) {
  return (
    <QuestionCard question="period" d={d} active={state === "open"} action={verb(d, "period", state)} onAction={ask}>
      {state === "closed" ? (
        d.idea.period && <p className="m-0 text-base text-encre-douce [overflow-wrap:anywhere]">{d.idea.period}</p>
      ) : (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            answer("period", { period: String(new FormData(e.currentTarget).get("period") ?? "") });
          }}
          className="flex flex-col gap-3"
        >
          <input name="period" defaultValue={d.idea.period} aria-labelledby="question-period" placeholder="Par exemple : en février, un samedi" autoComplete="off" maxLength={250} className={inputClass} />
          <Save busy={busy} error={error} close={close} />
        </form>
      )}
    </QuestionCard>
  );
}

const HELP = {
  audience: "Ces mots ouvriront la page d'inscription.",
  takeaways: "Une liste courte : ce que les participant·es sauront faire en repartant.",
};

function Words({ question, d, answer, busy, error, close, state, ask }: Shared & { question: "audience" | "takeaways" }) {
  const html = d.idea[question];
  const editable = d.idea[`${question}_editable`];
  const text = useRef("");
  const isOpen = state === "open" && editable;
  const source = d.idea[`${question}_source_html`] ?? "";
  useEffect(() => {
    if (isOpen) text.current = source;
  }, [isOpen, source]);
  return (
    <QuestionCard question={question} d={d} active={state === "open"} action={editable ? verb(d, question, state) : null} onAction={ask}>
      {!isOpen ? (
        html && <RichText html={html} className="text-base text-encre-douce [&>*:first-child]:mt-0 [&>*:last-child]:mb-0" />
      ) : (
        <>
          <p id={`help-${question}`} className="m-0 text-[15px] text-texte-discret">
            {HELP[question]}
          </p>
          <div className="rounded-xl border border-filet-champ bg-white">
            <DocumentEditor
              id={`editor-${question}`}
              label={questionTitle(question)}
              labelledBy={`question-${question}`}
              describedBy={`help-${question}`}
              initial={source}
              upload={(f) => sendFile(f, { hubId: null })}
              onChange={(v) => {
                text.current = v;
              }}
            />
          </div>
          <Save busy={busy} error={error} close={close} onSave={() => answer(question, { [question]: text.current })} />
        </>
      )}
    </QuestionCard>
  );
}

// ── The programme ────────────────────────────────────────────────────────────

const days = (n: number) => Array.from({ length: n }, (_, i) => i + 1);

function Program({ d, answer, busy, error, close, state, ask }: Shared) {
  const { program, duration_days: count } = d.idea;
  const last = Math.max(count, ...program.map((m) => m.day));
  return (
    <QuestionCard question="program" d={d} active={state === "open"} action={verb(d, "program", state)} onAction={ask}>
      {state === "closed" ? (
        program.length > 0 && (
          <div className="flex flex-col gap-3">
            {days(last).map((n) => {
              const moments = program.filter((m) => m.day === n);
              if (moments.length === 0) return null;
              return (
                <div key={n}>
                  {last > 1 && <h3 className="m-0 text-[15px] font-black text-encre">Jour {n}</h3>}
                  <ol className="m-0 list-none p-0">
                    {moments.map((m, i) => (
                      <li key={i} className="grid grid-cols-[62px_minmax(0,1fr)] gap-2.5 py-[7px]">
                        <span className="text-[15px] font-bold text-encre">{m.starts ? shortHour(m.starts) : ""}</span>
                        <span className="text-base text-encre-douce [overflow-wrap:anywhere]">
                          {m.title}
                          {m.note && <span className="block text-sm font-bold text-prune">{m.note}</span>}
                        </span>
                      </li>
                    ))}
                  </ol>
                </div>
              );
            })}
          </div>
        )
      ) : (
        <ProgramForm moments={program} count={last} busy={busy} error={error} close={close} onSave={(m) => answer("program", { program: m })} />
      )}
    </QuestionCard>
  );
}

type Row = { key: number; day: number; starts: string; ends: string; title: string; note: string };

function ProgramForm({ moments, count, busy, error, close, onSave }: { moments: Moment[]; count: number; busy: boolean; error: unknown; close: () => void; onSave: (m: Moment[]) => void }) {
  const key = useRef(0);
  const row = (x: Partial<Row>): Row => ({ key: ++key.current, day: 1, starts: "", ends: "", title: "", note: "", ...x });
  const [rows, setRows] = useState<Row[]>(() => (moments.length ? moments.map((m) => row({ day: m.day, starts: m.starts ?? "", ends: m.ends ?? "", title: m.title, note: m.note ?? "" })) : [row({ starts: "10:00" })]));
  const ids = useId();
  const change = (k: number, x: Partial<Row>) => setRows((rs) => rs.map((r) => (r.key === k ? { ...r, ...x } : r)));
  const add = () => {
    const before = rows.at(-1);
    const r = row({ day: before?.day ?? 1, starts: before?.ends ?? "" });
    setRows((rs) => [...rs, r]);
    requestAnimationFrame(() => document.getElementById(`${ids}-title-${r.key}`)?.focus());
  };
  const remove = (k: number) => {
    const i = rows.findIndex((r) => r.key === k);
    const next = rows[i + 1] ?? rows[i - 1];
    setRows((rs) => rs.filter((r) => r.key !== k));
    requestAnimationFrame(() => document.getElementById(next ? `${ids}-title-${next.key}` : `${ids}-add`)?.focus());
  };
  const send = (e: FormEvent) => {
    e.preventDefault();
    onSave(rows.map((r) => ({ day: r.day, starts: r.starts || null, ends: r.ends || null, title: r.title, note: r.note || null })));
  };
  const small = "text-[13px] font-bold text-texte-discret";
  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-3">
      <ol className="m-0 flex list-none flex-col gap-3 p-0">
        {rows.map((r, i) => (
          <li key={r.key} className="grid grid-cols-2 items-end gap-2.5 rounded-[14px] border border-encre/10 p-3 sm:grid-cols-[7.25rem_7.25rem_minmax(0,1fr)_2.75rem]">
            {count > 1 && (
              <label className={`col-span-2 flex items-center gap-2.5 sm:col-span-4 ${small}`}>
                Jour
                <select value={r.day} onChange={(e) => change(r.key, { day: Number(e.target.value) })} className={`${inputClass} w-24 px-3`}>
                  {days(count).map((n) => (
                    <option key={n} value={n}>
                      {n}
                    </option>
                  ))}
                </select>
              </label>
            )}
            <label className={`flex min-w-0 flex-col gap-1 ${small}`}>
              De
              <input type="time" value={r.starts} onChange={(e) => change(r.key, { starts: e.target.value })} className={`${inputClass} px-2.5 font-normal`} />
            </label>
            <label className={`flex min-w-0 flex-col gap-1 ${small}`}>
              À
              <input type="time" value={r.ends} onChange={(e) => change(r.key, { ends: e.target.value })} className={`${inputClass} px-2.5 font-normal`} />
            </label>
            <label className={`col-span-2 flex min-w-0 flex-col gap-1 sm:col-span-1 ${small}`}>
              Ce qui se passe
              <input id={`${ids}-title-${r.key}`} value={r.title} maxLength={160} onChange={(e) => change(r.key, { title: e.target.value })} autoComplete="off" className={`${inputClass} px-3 font-normal`} />
            </label>
            <button
              type="button"
              onClick={() => remove(r.key)}
              aria-label={`Retirer le moment ${i + 1}${r.title ? `, ${r.title}` : ""}`}
              className={`order-last col-span-2 inline-flex min-h-11 items-center justify-center rounded-full text-sm font-bold text-encre-douce hover:bg-survol-liste sm:order-none sm:col-span-1 sm:text-xl sm:font-normal ${focus}`}
            >
              <span aria-hidden="true" className="sm:hidden">
                Retirer
              </span>
              <span aria-hidden="true" className="hidden sm:inline">
                ×
              </span>
            </button>
            <label className={`col-span-2 flex min-w-0 flex-col gap-1 sm:col-span-3 ${small}`}>
              Note, facultative
              <input value={r.note} onChange={(e) => change(r.key, { note: e.target.value })} autoComplete="off" className={`${inputClass} px-3 font-normal`} />
            </label>
          </li>
        ))}
      </ol>
      <button id={`${ids}-add`} type="button" onClick={add} className={`${plain} self-start border-dashed`}>
        Ajouter un moment
      </button>
      <Save busy={busy} error={error} close={close} />
    </form>
  );
}

function Facilitators({ d, answer, busy, error, close, state, ask }: Shared) {
  const { facilitators, facilitators_note: note } = d.idea;
  const [chosen, setChosen] = useState<number[]>(() => facilitators.map((f) => f.id));
  const [text, setText] = useState(note);
  return (
    <QuestionCard question="facilitators" d={d} active={state === "open"} action={verb(d, "facilitators", state)} onAction={ask}>
      {state === "closed" ? (
        (facilitators.length > 0 || note) && (
          <div className="flex flex-col gap-2">
            {facilitators.map((f) => (
              <span key={f.id} className="flex items-center gap-3 text-base font-bold text-encre">
                <Avatar name={f.name} size={34} />
                {f.name}
              </span>
            ))}
            {note && <p className="m-0 text-base text-encre-douce [overflow-wrap:anywhere]">{note}</p>}
          </div>
        )
      ) : (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            answer("facilitators", { facilitator_ids: chosen, facilitators_note: text });
          }}
          className="flex flex-col gap-3.5"
        >
          <MultipleSearchField label="Dans l'annuaire" options={d.choices.facilitators.map((f) => ({ id: f.id, label: f.name }))} field_values={chosen} onChange={setChosen} />
          <label className={labelClass}>
            Ou le profil à trouver
            <input value={text} onChange={(e) => setText(e.target.value)} placeholder="Par exemple : un·e guide nature" autoComplete="off" maxLength={250} className={`${inputClass} font-normal`} />
          </label>
          <Save busy={busy} error={error} close={close} />
        </form>
      )}
    </QuestionCard>
  );
}

// ── The price ────────────────────────────────────────────────────────────────

function Price({ d, active, ask }: { d: IdeaCard; active: boolean; ask: () => void }) {
  const p = d.idea.price;
  const cell = (term: string, value: string, detail: string | null) => (
    <div className="flex min-w-0 flex-col-reverse justify-end gap-px">
      {detail && <dd className="m-0 text-sm text-texte-discret">{detail}</dd>}
      <dd className="m-0 text-[22px] font-black leading-tight text-encre">{value}</dd>
      <dt className="text-sm text-texte-discret">{term}</dt>
    </div>
  );
  const people = p?.participants ? `${plural(p.participants, "personne", "personnes")}` : null;
  return (
    <QuestionCard question="price" d={d} active={active} action="Calculer" onAction={ask}>
      {p ? (
        <dl className="m-0 grid grid-cols-2 gap-3.5 sm:grid-cols-3">
          {cell(p.practiced ? "Prix choisi" : "Prix conseillé", `${euros(p.price_cents)} TVAC`, people && `pour ${people}`)}
          {p.break_even !== null && cell("Frais couverts dès", p.break_even === 0 ? "la première inscription" : plural(p.break_even, "inscrit·e", "inscrit·es"), null)}
          {p.net_cents !== null && people && cell("Reste à l'Academy", euros(p.net_cents), `à ${people}`)}
        </dl>
      ) : (
        active && <p className="m-0 text-[15px] text-encre-douce">Le calculateur part des frais et du nombre de personnes, et propose un prix.</p>
      )}
    </QuestionCard>
  );
}

function Pricing({ d, busy, error, onSave, onClose }: { d: IdeaCard; busy: boolean; error: unknown; onSave: (f: NonNullable<IdeaWriting["price_estimate"]>) => void; onClose: () => void }) {
  const act: Act = (g) => {
    if (g.gesture === "calcul") onSave(g.fields);
  };
  return (
    <Modal
      wide
      titleId="prix-calcul"
      onClose={onClose}
      bar={
        <div className="flex items-center justify-between gap-3 px-4 py-1.5 sm:px-7">
          <span className="min-w-0 truncate text-[15px] text-texte-discret">{d.idea.title}</span>
          <button type="button" onClick={onClose} className={quiet}>
            Fermer
          </button>
        </div>
      }
    >
      <div className="pb-6 [&_section]:bg-transparent [&_section]:p-0 [&_section]:shadow-none">
        <CalculationBlock
          template
          wording={{ title: "À quel prix\u00a0?", save: "Enregistrer ce prix", saved: "Prix enregistré." }}
          page={{ calculation: d.calculation, base: null }}
          busy={busy}
          can_act={act}
          echos={() => ({ refusal: error ? messageOf(error) : null, ok: "" })}
        />
      </div>
    </Modal>
  );
}

// ── Beside the questions ─────────────────────────────────────────────────────

function Notes({ d }: { d: IdeaCard }) {
  const { idea } = d;
  const gesture = useIdeaGesture();
  const [editing, setEditing] = useState(false);
  const text = useRef("");
  const edit = () => {
    text.current = idea.notes_source_html ?? "";
    setEditing(true);
  };
  return (
    <section aria-labelledby="idea-notes" className={`${card} flex min-w-0 flex-col gap-2.5 px-[22px] py-5`}>
      <div className="flex items-center justify-between gap-3">
        <h2 id="idea-notes" className="m-0 text-lg font-black text-encre">
          Notes
        </h2>
        {!editing && idea.notes_editable && (
          <button type="button" onClick={edit} className={`${textLink} -my-2`}>
            {idea.notes ? "Modifier" : "Écrire"}
            <span className="sr-only"> les notes</span>
          </button>
        )}
      </div>
      {editing ? (
        <>
          <div className="rounded-xl border border-filet-champ bg-white">
            <DocumentEditor id="editor-notes" label="Notes" labelledBy="idea-notes" initial={idea.notes_source_html ?? ""} upload={(f) => sendFile(f, { hubId: null })} onChange={(v) => { text.current = v; }} />
          </div>
          <Save
            busy={gesture.isPending}
            error={gesture.error}
            close={() => setEditing(false)}
            onSave={() => !gesture.isPending && gesture.mutate({ gesture: "write", id: idea.id, body: { notes: text.current } }, { onSuccess: () => setEditing(false) })}
          />
        </>
      ) : idea.notes ? (
        <RichText html={idea.notes} className="text-[15px] text-encre-douce [&>*:first-child]:mt-0 [&>*:last-child]:mb-0" />
      ) : (
        <p className="m-0 text-[15px] text-texte-discret">Tout ce qui ne rentre pas dans les sept questions : liens, contacts, souvenirs d'une édition.</p>
      )}
      {idea.tags.length > 0 && <p className="m-0 text-sm text-texte-discret">{idea.tags.map((t) => `#${t}`).join(" ")}</p>}
    </section>
  );
}

function Edit({ d, onClose }: { d: IdeaCard; onClose: () => void }) {
  const { idea, choices } = d;
  const gesture = useIdeaGesture();
  const [title, setTitle] = useState(idea.title);
  const [type, setType] = useState(idea.type?.id ?? null);
  const [owner, setOwner] = useState(idea.owner?.id ?? null);
  const [theme, setTheme] = useState(idea.theme ?? "");
  const [length, setLength] = useState(String(idea.duration_days));
  const [places, setPlaces] = useState(idea.max_participants === null ? "" : String(idea.max_participants));
  const [tags, setTags] = useState(idea.tags.join(", "));
  const [empty, setEmpty] = useState(false);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (gesture.isPending) return;
    if (!title.trim()) {
      setEmpty(true);
      document.getElementById("idea-title")?.focus();
      return;
    }
    gesture.mutate(
      {
        gesture: "write",
        id: idea.id,
        body: {
          title: title.trim(), training_type_id: type, owner_id: owner, theme, duration_days: Number(length) || 1, max_participants: places ? Number(places) : null,
          tags: tags.split(",").map((t) => t.trim().replace(/^#/, "")).filter(Boolean),
        },
      },
      { onSuccess: onClose },
    );
  };
  return (
    <Modal titleId="idea-edit" onClose={onClose}>
      <form onSubmit={send} noValidate className="flex flex-col gap-4 pb-6">
        <h2 id="idea-edit" className="m-0 text-[23px] font-black text-encre">
          Modifier l'idée
        </h2>
        <label className={labelClass}>
          Nom
          <input id="idea-title" value={title} onChange={(e) => { setTitle(e.target.value); setEmpty(false); }} aria-invalid={empty || undefined} aria-describedby={empty ? "idea-title-error" : undefined} autoComplete="off" className={`${inputClass} font-normal`} />
        </label>
        {empty && (
          <p id="idea-title-error" className="m-0 -mt-2 text-sm font-bold text-alerte">
            Donne un nom à l'idée.
          </p>
        )}
        <div className="grid gap-4 sm:grid-cols-2">
          <SearchField label="Type d'activité" options={choices.types.map((t) => ({ id: t.id, label: t.name, color: t.color }))} value={type} onChange={setType} empty="Pas encore choisi" />
          <SearchField label="Portée par" options={choices.people.map((p) => ({ id: p.id, label: p.name }))} value={owner} onChange={setOwner} empty="Personne" />
          <label className={labelClass}>
            Nombre de jours
            <input type="number" inputMode="numeric" min={1} max={60} value={length} onChange={(e) => setLength(e.target.value)} className={`${inputClass} font-normal`} />
          </label>
          <label className={labelClass}>
            Places au maximum
            <input type="number" inputMode="numeric" min={0} value={places} onChange={(e) => setPlaces(e.target.value)} placeholder="Comme le type d'activité" className={`${inputClass} font-normal`} />
          </label>
          <label className={labelClass}>
            Thème
            <select value={theme} onChange={(e) => setTheme(e.target.value)} className={`${inputClass} font-normal`}>
              <option value="">Sans thème</option>
              {choices.themes.map((t) => (
                <option key={t.key} value={t.key}>
                  {t.label}
                </option>
              ))}
            </select>
          </label>
          <label className={labelClass}>
            Tags, séparés par des virgules
            <input value={tags} onChange={(e) => setTags(e.target.value)} placeholder="printemps, verger" autoComplete="off" className={`${inputClass} font-normal`} />
          </label>
        </div>
        <Refusal error={gesture.error} />
        <div className="flex flex-wrap items-center justify-end gap-2">
          <button type="button" onClick={onClose} className={quiet}>
            Annuler
          </button>
          <button type="submit" aria-disabled={gesture.isPending} className={dark}>
            Enregistrer
          </button>
        </div>
      </form>
    </Modal>
  );
}
