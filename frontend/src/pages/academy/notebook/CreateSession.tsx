import { useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { useCreateIdeaSession, useIdeaCard, useIdeaGesture, type IdeaCard } from "../../../api/academyIdeas";
import { ApiError } from "../../../api/client";
import { shortHour } from "../../../lib/program";
import { Icon } from "../../../ui/Icon";
import { card, createButton, useLens } from "../AcademyLayout";
import { SearchField } from "../newSession/SearchField";
import { inputClass, labelClass, messageOf, NotebookScreen, pathOf, plural, Refusal, screenTitle, sectionTitle, textLink } from "./parts";

// « Créer l'activité » from an idea: only the date is asked. Everything else comes
// from the card, over the template of the type; the session opens, and the card stays.
export function CreateSession() {
  const id = Number(useParams().id);
  const lens = useLens();
  const query = useIdeaCard(id, lens === true);
  return (
    <NotebookScreen
      trail={[{ label: "Idées", to: "/academy/ideas" }, { label: query.data?.idea.title ?? "Idée", to: `/academy/ideas/${id}` }, { label: "Créer l'activité" }]}
      lens={lens}
      query={query}
    >
      {query.data && <Page key={id} d={query.data} />}
    </NotebookScreen>
  );
}

type Day = { date: string; starts: string; ends: string };

// The hours of a day: from its first moment to its last, when the programme says it.
function hoursOf(program: IdeaCard["idea"]["program"], day: number): { starts: string; ends: string } {
  const moments = program.filter((m) => m.day === day);
  const starts = moments.map((m) => m.starts).filter((t): t is string => Boolean(t)).sort();
  const ends = moments.flatMap((m) => [m.ends, m.starts]).filter((t): t is string => Boolean(t)).sort();
  const first = starts[0] ?? "09:00";
  const last = ends.at(-1);
  return { starts: first, ends: moments.some((m) => m.ends) && last && last > first ? last : first < "17:00" ? "17:00" : "22:00" };
}

const nextDay = (iso: string, n: number) => {
  const d = new Date(`${iso}T12:00:00Z`);
  if (Number.isNaN(d.getTime())) return "";
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
};

function Page({ d }: { d: IdeaCard }) {
  const { idea, session_preview: p } = d;
  const navigate = useNavigate();
  const create = useCreateIdeaSession(idea.id);
  const write = useIdeaGesture();
  const [days, setDays] = useState<Day[]>(() => Array.from({ length: idea.duration_days }, (_, i) => ({ date: "", ...hoursOf(idea.program, i + 1) })));
  const [workflow, setWorkflow] = useState(true);
  const [announce, setAnnounce] = useState(true);
  const [refusal, setRefusal] = useState<{ text: string; field: "date" | "type" | null } | null>(null);
  const alert = useRef<HTMLParagraphElement>(null);

  const toNotify = d.interest?.to_notify ?? 0;

  const change = (i: number, x: Partial<Day>) => {
    setRefusal(null);
    setDays((ds) =>
      ds.map((day, n) => {
        if (n === i) return { ...day, ...x };
        // The first date gives the following ones, as long as they are empty.
        if (i === 0 && x.date && n > 0 && !day.date) return { ...day, date: nextDay(x.date, n) };
        return day;
      }),
    );
  };
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending || write.isPending) return;
    const missing = days.findIndex((day) => !day.date);
    if (missing >= 0) {
      setRefusal({ text: days.length > 1 ? "Indique la date de chaque journée." : "Indique la date.", field: "date" });
      document.getElementById(`day-${missing}`)?.focus();
      return;
    }
    if (!idea.type) {
      setRefusal({ text: "Choisis d'abord le type d'activité.", field: "type" });
      document.querySelector<HTMLElement>("#create-type input")?.focus();
      return;
    }
    setRefusal(null);
    create.mutate(
      { days, start_workflow: workflow && p.workflow_steps > 0, ...(toNotify > 0 ? { announce } : {}) },
      {
        onSuccess: (session) => void navigate(pathOf(session.url)),
        onError: (err) => {
          setRefusal({ text: err instanceof ApiError ? messageOf(err) : "Impossible de créer l'activité. Réessaie dans un instant.", field: null });
          requestAnimationFrame(() => alert.current?.focus());
        },
      },
    );
  };

  const moments = idea.program;
  const times = hoursOf(moments, 1);
  const venue = idea.venue && [idea.venue.name, idea.venue.town].filter(Boolean).join(", ");
  const places = [p.places ? `${p.places} au maximum` : null, idea.price?.break_even ? `frais couverts dès ${idea.price.break_even}` : null].filter(Boolean).join(", ");
  const fromType = idea.type ? `D'après « ${idea.type.name} »` : null;

  return (
    <>
      <h1 className={screenTitle}>Créer l'activité</h1>
      <form onSubmit={send} noValidate className="grid items-start gap-[22px] lg:grid-cols-[minmax(0,1fr)_400px]">
        <div className="flex min-w-0 flex-col gap-[22px]">
          <section aria-labelledby="create-date" className={`${card} flex flex-col gap-3.5 px-[22px] py-5`}>
            <h2 id="create-date" className={sectionTitle}>
              {days.length > 1 ? "Il ne reste que les dates" : "Il ne reste que la date"}
            </h2>
            {days.map((day, i) => (
              <div key={i} role={days.length > 1 ? "group" : undefined} aria-label={days.length > 1 ? `Jour ${i + 1}` : undefined} className="grid grid-cols-2 gap-3.5 sm:grid-cols-[1.5fr_1fr_1fr]">
                <label className={`${labelClass} col-span-2 sm:col-span-1`}>
                  {days.length > 1 ? `Jour ${i + 1}` : "Journée"}
                  <input
                    id={`day-${i}`}
                    type="date"
                    required
                    value={day.date}
                    onChange={(e) => change(i, { date: e.target.value })}
                    aria-invalid={(refusal?.field === "date" && !day.date) || undefined}
                    aria-describedby={refusal?.field === "date" ? "create-refusal" : undefined}
                    className={`${inputClass} font-normal`}
                  />
                </label>
                <label className={labelClass}>
                  De
                  <input type="time" value={day.starts} onChange={(e) => change(i, { starts: e.target.value })} className={`${inputClass} font-normal`} />
                </label>
                <label className={labelClass}>
                  À
                  <input type="time" value={day.ends} onChange={(e) => change(i, { ends: e.target.value })} className={`${inputClass} font-normal`} />
                </label>
              </div>
            ))}
            {d.interest?.preferred_period && <p className="m-0 text-[15px] text-texte-discret [overflow-wrap:anywhere]">Période préférée des personnes intéressées : {d.interest.preferred_period}</p>}
            {idea.period && idea.period !== d.interest?.preferred_period && <p className="m-0 text-[15px] text-texte-discret">Période imaginée : {idea.period}</p>}
          </section>

          <section aria-labelledby="create-taken" className={`${card} flex flex-col gap-1.5 px-[22px] py-5`}>
            <div className="flex flex-wrap items-center justify-between gap-x-4">
              <h2 id="create-taken" className={sectionTitle}>
                Repris de l'idée
              </h2>
              <Link to={`/academy/ideas/${idea.id}`} className={`${textLink} -my-2`}>
                Compléter la fiche
              </Link>
            </div>
            <dl className="m-0">
              <Line term="Nom" value={idea.title} />
              {idea.type ? (
                <Line term="Type" value={idea.type.name} detail="Apporte ses e-mails, ses tâches et ses réglages" />
              ) : (
                <Line term="Type">
                  <div id="create-type" className="flex flex-col gap-1.5">
                    <SearchField
                      label="À choisir pour créer l'activité"
                      options={d.choices.types.map((t) => ({ id: t.id, label: t.name, color: t.color }))}
                      value={null}
                      onChange={(type) => {
                        setRefusal(null);
                        if (type) write.mutate({ gesture: "write", id: idea.id, body: { training_type_id: type } });
                      }}
                      help="Il apporte ses e-mails, ses tâches et ses réglages."
                    />
                    <Refusal error={write.error} />
                  </div>
                </Line>
              )}
              <Line term="Lieu" value={venue} />
              <Line term="Animation" value={p.facilitators.join(", ")} detail={p.facilitators.length > 0 && p.facilitators_from_type ? fromType : idea.facilitators_note || null} />
              <Line term="Places" value={places} />
              <Line term="Prix" value={p.price_euros ? `${p.price_euros.replace(".", ",")} € TVAC, ${Number(p.vat_rate).toLocaleString("fr-BE")} % de TVA` : null} detail={p.price_euros && p.price_from_type ? fromType : null} />
              <Line term="Programme" value={moments.length > 0 ? `${plural(moments.length, "moment", "moments")}${days.length === 1 && moments.some((m) => m.starts) ? `, de ${shortHour(times.starts)} à ${shortHour(times.ends)}` : ""}` : null} />
              <Line term="Texte du site" value={p.public_text ? "Pour qui, et ce qu'on en retient" : null} />
            </dl>
          </section>
        </div>

        <div className="flex min-w-0 flex-col gap-[18px]">
          <section aria-labelledby="create-also" className={`${card} flex flex-col gap-3 px-[22px] py-5`}>
            <h2 id="create-also" className={sectionTitle}>
              En même temps
            </h2>
            {p.workflow_steps > 0 && (
              <label className="flex items-start gap-3 py-1">
                <input type="checkbox" checked={workflow} onChange={(e) => setWorkflow(e.target.checked)} className="mt-0.5 size-[22px] flex-none accent-vert-action" />
                <span>
                  <span className="block text-base font-bold text-encre">Lancer le workflow</span>
                  <span className="block text-sm text-texte-discret">Les tâches de préparation arrivent dans Tâches</span>
                </span>
              </label>
            )}
            {toNotify > 0 && (
              <label className="flex items-start gap-3 py-1">
                <input type="checkbox" checked={announce} onChange={(e) => setAnnounce(e.target.checked)} className="mt-0.5 size-[22px] flex-none accent-vert-action" />
                <span>
                  <span className="block text-base font-bold text-encre">{toNotify > 1 ? `Prévenir les ${toNotify} personnes intéressées` : "Prévenir la personne intéressée"}</span>
                  <span className="block text-sm text-texte-discret">Un e-mail, le jour où l'activité passe à «&nbsp;Publiée&nbsp;» avec les inscriptions ouvertes</span>
                </span>
              </label>
            )}
            <div className="flex items-start gap-3 py-1">
              <span aria-hidden="true" className="mt-0.5 flex size-[22px] flex-none items-center justify-center text-ton-succes">
                <Icon name="check" size={20} />
              </span>
              <span>
                <span className="block text-base font-bold text-encre">La fiche de l'idée reste</span>
                <span className="block text-sm text-texte-discret">Pour refaire l'activité plus tard</span>
              </span>
            </div>
          </section>
          {refusal && (
            <p ref={alert} id="create-refusal" tabIndex={-1} role="alert" className="m-0 text-[15px] font-bold text-alerte focus:outline-none">
              {refusal.text}
            </p>
          )}
          <button type="submit" aria-disabled={create.isPending} className={`${createButton} min-h-[50px]! text-base! aria-disabled:cursor-wait aria-disabled:opacity-60`}>
            {create.isPending ? "Création…" : "Créer l'activité"}
          </button>
        </div>
      </form>
    </>
  );
}

function Line({ term, value, detail, children }: { term: string; value?: string | null; detail?: string | null; children?: ReactNode }) {
  return (
    <div className="grid grid-cols-[92px_minmax(0,1fr)] gap-3.5 border-b border-encre/10 py-3 last:border-0 sm:grid-cols-[118px_minmax(0,1fr)]">
      <dt className="text-[15px] text-texte-discret">{term}</dt>
      <dd className="m-0 flex min-w-0 flex-col gap-px">
        {children ?? <span className={value ? "text-base font-bold text-encre [overflow-wrap:anywhere]" : "text-base text-texte-discret"}>{value || "À compléter après"}</span>}
        {detail && <span className="text-sm text-texte-discret">{detail}</span>}
      </dd>
    </div>
  );
}
