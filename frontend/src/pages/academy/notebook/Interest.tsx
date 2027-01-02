import { useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useParams } from "react-router";
import { useIdeaGesture, useIdeaInterest, useWriteInterest, type IdeaInterest, type InterestTest, type InterestWriting, type PriceAnswer } from "../../../api/academyIdeas";
import { Icon } from "../../../ui/Icon";
import { Modal } from "../../../ui/Modal";
import { card, createButton, focus, useLens } from "../AcademyLayout";
import { euros } from "./IdeaPage";
import { inputClass, labelClass, NotebookScreen, plain, plural, quiet, Refusal, screenTitle, sectionTitle, textLink } from "./parts";

// The interest test of an idea, for the team (Michael, 2027-01-02): one public question,
// its link, and what the answers say. Before the first one, the question itself.
export function Interest() {
  const id = Number(useParams().id);
  const lens = useLens();
  const query = useIdeaInterest(id, lens === true);
  const idea = query.data?.idea;
  return (
    <NotebookScreen trail={[{ label: "Idées", to: "/academy/ideas" }, { label: idea?.title ?? "Idée", to: `/academy/ideas/${id}` }, { label: "Test d'envie" }]} lens={lens} query={query}>
      {query.data && (query.data.test ? <Results key={id} d={query.data} test={query.data.test} /> : <Opening key={id} d={query.data} />)}
    </NotebookScreen>
  );
}

const PRICE_ANSWERS: { key: PriceAnswer; label: string }[] = [
  { key: "yes", label: "Oui" },
  { key: "too_expensive", label: "Trop cher" },
  { key: "unsure", label: "Je ne sais pas" },
];

const date = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`)).replace(/^1 /, "1er ");
const lower = (s: string) => s.charAt(0).toLowerCase() + s.slice(1);
const upper = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

// ── The answers ──────────────────────────────────────────────────────────────

function Results({ d, test }: { d: IdeaInterest; test: InterestTest }) {
  const [editing, setEditing] = useState(false);
  const write = useWriteInterest(d.idea.id);
  const publicPage = test.url;
  const title = test.total === 0 ? "Pas encore de réponse" : plural(test.total, "personne intéressée", "personnes intéressées");
  return (
    <>
      <header className="flex items-start justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-1.5">
          <h1 className={screenTitle}>{title}</h1>
          <p className="m-0 text-[17px] text-texte-discret">
            {test.total === 0 ? `Test créé le ${date(test.since)}` : `Réponses reçues depuis le ${date(test.since)}`}
            {!test.open && ", test clos"}
          </p>
        </div>
        <button type="button" aria-haspopup="dialog" onClick={() => setEditing(true)} className={plain}>
          Modifier
        </button>
      </header>

      <div className="grid items-start gap-[18px] lg:grid-cols-[minmax(0,1fr)_340px] lg:gap-x-[22px]">
        <div className="grid min-w-0 gap-5 md:grid-cols-2">
          <Bars id="interest-periods" title="À quelle période&nbsp;?" total={test.total} rows={test.period_counts.map((p) => ({ label: p.label, count: p.count }))} wide={test.price_cents === null} />
          {test.price_cents !== null && (
            <Bars id="interest-price" title={`À ${euros(test.price_cents)}, tu viens ?`} total={test.total} rows={PRICE_ANSWERS.map((a) => ({ label: a.label, count: test.price_counts[a.key] }))} />
          )}
          <section aria-labelledby="interest-words" className={`${card} flex min-w-0 flex-col gap-3.5 px-[22px] py-5 md:col-span-2`}>
            <h2 id="interest-words" className={smallTitle}>
              Ce que les gens en disent
            </h2>
            {test.comments.length > 0 ? (
              <ul className="m-0 flex list-none flex-col gap-4 p-0">
                {test.comments.map((c) => (
                  <li key={c.id}>
                    <p className="m-0 whitespace-pre-line text-base text-encre [overflow-wrap:anywhere]">«&nbsp;{c.text}&nbsp;»</p>
                    {c.first_name && <p className="m-0 text-sm text-texte-discret">{c.first_name}</p>}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="m-0 text-[15px] text-texte-discret">Les mots laissés par les gens s'affichent ici.</p>
            )}
          </section>
        </div>

        <div className="flex min-w-0 flex-col gap-[18px] max-lg:order-first">
          {test.total > 0 && <Verdict d={d} test={test} />}
          <section aria-labelledby="interest-share" className={`${card} flex flex-col gap-2.5 px-[22px] py-5`}>
            <h2 id="interest-share" className={smallTitle}>
              Partager le test
            </h2>
            {test.open ? (
              <>
                <p className="m-0 text-[15px] text-encre-douce">Une question publique, sans compte à créer.</p>
                <CopyLink url={test.url} />
              </>
            ) : (
              <p className="m-0 text-[15px] text-encre-douce">Le test est clos : son lien ne prend plus de réponse.</p>
            )}
            <Refusal error={write.error} />
            <div className={test.open ? "-mb-2.5 flex flex-wrap justify-between gap-x-4" : "flex flex-col"}>
              {test.open && (
                <a href={publicPage} target="_blank" rel="noreferrer" className={textLink}>
                  Voir la page publique
                </a>
              )}
              <button type="button" aria-disabled={write.isPending} onClick={() => !write.isPending && write.mutate({ open: !test.open })} className={test.open ? textLink : plain}>
                {test.open ? "Clore le test" : "Rouvrir le test"}
              </button>
            </div>
          </section>
        </div>
      </div>

      {editing && (
        <Modal titleId="interest-edit" onClose={() => setEditing(false)}>
          <div className="flex flex-col gap-4 pb-6">
            <h2 id="interest-edit" className={sectionTitle}>
              Modifier le test
            </h2>
            <QuestionForm id={d.idea.id} start={test} priceKept={test.total > 0} submit="Enregistrer" onSaved={() => setEditing(false)} onCancel={() => setEditing(false)} />
          </div>
        </Modal>
      )}
    </>
  );
}

const smallTitle = "m-0 text-lg font-black leading-tight text-encre";

// One bar per answer, out of everyone who answered. The longest one stands out.
function Bars({ id, title, rows, total, wide = false }: { id: string; title: ReactNode; rows: { label: string; count: number }[]; total: number; wide?: boolean }) {
  const best = Math.max(...rows.map((r) => r.count));
  return (
    <section aria-labelledby={id} className={`${card} flex min-w-0 flex-col gap-3 px-[22px] py-5 ${wide ? "md:col-span-2" : ""}`}>
      <h2 id={id} className={smallTitle}>
        {title}
      </h2>
      <ul className="m-0 flex list-none flex-col gap-3 p-0">
        {rows.map((r) => (
          <li key={r.label} className="grid grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)_28px] items-center gap-3">
            <span className="text-[15px] leading-tight text-encre [overflow-wrap:anywhere]">{r.label}</span>
            <span aria-hidden="true" className="h-3 overflow-hidden rounded-full bg-[#efe3d0]">
              <span className={`block h-full ${r.count === best ? "bg-prune" : "bg-[#a9a3cf]"}`} style={{ width: `${total > 0 ? (r.count / total) * 100 : 0}%` }} />
            </span>
            <span className="text-right text-base font-black text-encre">{r.count}</span>
          </li>
        ))}
      </ul>
    </section>
  );
}

// The sentence the numbers add up to. The « oui » counted are those of the people who
// can come at that period: two separate majorities would promise too much.
function verdict(d: IdeaInterest, test: InterestTest): string {
  const best = test.period_counts[0];
  const need = d.idea.break_even;
  if (!best || best.count === 0) return "Personne n'a encore choisi une période proposée.";
  const period = upper(best.label);
  if (test.price_cents === null) return `${period} arrive en tête, avec ${plural(best.count, "personne", "personnes")}.`;
  const price = euros(test.price_cents);
  const yes = `${best.yes} oui`;
  if (need === null) return `${period} arrive en tête : ${yes} à ${price}.`;
  if (best.yes >= Math.max(need, 1)) return need > 0 ? `${period} et ${price} tiennent la route : ${yes}, il en faut ${need} pour couvrir les frais.` : `${period} et ${price} tiennent la route : ${yes}.`;
  return `${period} arrive en tête : ${yes} à ${price}, il en faut ${need} pour couvrir les frais.`;
}

function Verdict({ d, test }: { d: IdeaInterest; test: InterestTest }) {
  const gesture = useIdeaGesture();
  const best = test.period_counts[0];
  const kept = best && d.idea.period === best.label;
  return (
    <section aria-labelledby="interest-verdict" className={`${card} flex flex-col gap-3.5 px-[22px] py-5`}>
      <h2 id="interest-verdict" className={smallTitle}>
        Ce que ça dit
      </h2>
      <p className="m-0 text-[17px] font-bold leading-snug text-encre [overflow-wrap:anywhere]">{verdict(d, test)}</p>
      {best && best.count > 0 && !kept && (
        <button
          type="button"
          aria-disabled={gesture.isPending}
          onClick={() => !gesture.isPending && gesture.mutate({ gesture: "write", id: d.idea.id, body: { period: best.label } })}
          className={`${createButton} min-h-11! aria-disabled:opacity-60`}
        >
          Garder {lower(best.label)}
        </button>
      )}
      <p role="status" className="m-0 text-[15px] text-encre-douce empty:sr-only">
        {kept && "C'est la période de la fiche."}
      </p>
      <Refusal error={gesture.error} />
    </section>
  );
}

function CopyLink({ url }: { url: string }) {
  const [state, setState] = useState<"idle" | "copied" | "failed">("idle");
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(url);
      setState("copied");
    } catch {
      setState("failed");
    }
  };
  return (
    <>
      <button type="button" onClick={() => void copy()} className={plain}>
        <Icon name={state === "copied" ? "check" : "link"} size={17} />
        {state === "copied" ? "Lien copié" : "Copier le lien"}
      </button>
      <p role="status" className={state === "failed" ? "m-0 text-sm text-encre-douce [overflow-wrap:anywhere]" : "sr-only"}>
        {state === "copied" ? "Lien copié." : state === "failed" ? `Copie ce lien à la main : ${url}` : ""}
      </p>
    </>
  );
}

// ── The question ─────────────────────────────────────────────────────────────

function Opening({ d }: { d: IdeaInterest }) {
  return (
    <>
      <header className="flex flex-col gap-1.5">
        <h1 className={screenTitle}>Tester l'envie</h1>
        <p className="m-0 text-[17px] text-texte-discret">Avant de fixer une date, demande aux gens s'ils viendraient.</p>
      </header>
      <div className="grid items-start gap-[18px] lg:grid-cols-[minmax(0,1fr)_340px] lg:gap-x-[22px]">
        <section aria-labelledby="interest-question" className={`${card} flex min-w-0 flex-col gap-4 px-[22px] py-5`}>
          <h2 id="interest-question" className={sectionTitle}>
            La question
          </h2>
          <QuestionForm id={d.idea.id} start={d.suggestion} submit="Ouvrir le test" />
        </section>
        <section aria-labelledby="interest-how" className={`${card} flex flex-col gap-2.5 px-[22px] py-5 text-[15px] text-encre-douce`}>
          <h2 id="interest-how" className={smallTitle}>
            Comment ça marche
          </h2>
          <p className="m-0">Tu reçois un lien à partager où tu veux. On y répond en une minute, sans compte.</p>
          <p className="m-0">Chaque personne laisse son e-mail. Elle reçoit un seul message, si l'activité se fait.</p>
          <p className="m-0">Les réponses arrivent ici, visibles de l'équipe seulement.</p>
        </section>
      </div>
    </>
  );
}

type Row = { key: number; text: string };
const MAX_PERIODS = 8;

function QuestionForm({ id, start, priceKept = false, submit, onSaved, onCancel }: { id: number; start: IdeaInterest["suggestion"]; priceKept?: boolean; submit: string; onSaved?: () => void; onCancel?: () => void }) {
  const write = useWriteInterest(id);
  const ids = useId();
  const key = useRef(0);
  const row = (text = ""): Row => ({ key: ++key.current, text });
  const [question, setQuestion] = useState(start.question);
  const [intro, setIntro] = useState(start.intro);
  // Two lines at least: a single period is not a choice.
  const [periods, setPeriods] = useState<Row[]>(() => [...start.periods.map(row), ...(start.periods.length < 2 ? Array.from({ length: 2 - start.periods.length }, () => row()) : [])]);
  const [price, setPrice] = useState(start.price_cents === null ? "" : String(start.price_cents / 100).replace(".", ","));
  const [refusal, setRefusal] = useState<{ text: string; field: string } | null>(null);

  const refuse = (text: string, field: string) => {
    setRefusal({ text, field });
    document.getElementById(field)?.focus();
  };
  const add = () => {
    const r = row();
    setPeriods((ps) => [...ps, r]);
    requestAnimationFrame(() => document.getElementById(`${ids}-period-${r.key}`)?.focus());
  };
  const remove = (k: number) => {
    setPeriods((ps) => ps.filter((p) => p.key !== k));
    requestAnimationFrame(() => document.getElementById(`${ids}-add`)?.focus());
  };
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (write.isPending) return;
    setRefusal(null);
    const chosen = periods.map((p) => p.text.trim()).filter(Boolean);
    const cents = price.trim() === "" ? null : Math.round(Number(price.trim().replace(/\s|€/g, "").replace(",", ".")) * 100);
    if (!question.trim()) return refuse("Écris la question.", `${ids}-question`);
    if (chosen.length === 0) return refuse("Propose au moins une période.", `${ids}-period-${periods[0]?.key}`);
    if (cents !== null && !(cents > 0)) return refuse("Écris un prix en euros, ou laisse vide.", `${ids}-price`);
    const body: InterestWriting = { question: question.trim(), intro: intro.trim(), periods: chosen, ...(priceKept ? {} : { price_cents: cents }) };
    write.mutate(body, { onSuccess: onSaved });
  };
  const wrong = (field: string) => (refusal?.field === field ? { "aria-invalid": true, "aria-describedby": `${ids}-refusal` } : {});

  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-4">
      <label className={labelClass}>
        Question
        <input id={`${ids}-question`} value={question} onChange={(e) => setQuestion(e.target.value)} maxLength={160} autoComplete="off" {...wrong(`${ids}-question`)} className={`${inputClass} font-normal`} />
      </label>
      <div className="flex flex-col gap-1.5">
        <label className={labelClass}>
          En quelques mots
          <textarea value={intro} onChange={(e) => setIntro(e.target.value)} rows={4} maxLength={1000} placeholder="Ce qu'on y fait, et ce qu'on en retient" className={`${inputClass} py-2.5 font-normal`} />
        </label>
        <p className="m-0 text-sm text-texte-discret">La page ajoute à la fin&nbsp;: «&nbsp;On l'organise si assez de monde en a envie.&nbsp;»</p>
      </div>
      <fieldset className="m-0 flex min-w-0 flex-col gap-2.5 border-0 p-0">
        <legend className="mb-1.5 p-0 text-[15px] font-bold text-encre">Périodes proposées</legend>
        {periods.map((p, i) => (
          <div key={p.key} className="flex items-center gap-1.5">
            <input
              id={`${ids}-period-${p.key}`}
              value={p.text}
              onChange={(e) => setPeriods((ps) => ps.map((x) => (x.key === p.key ? { ...x, text: e.target.value } : x)))}
              aria-label={`Période ${i + 1}`}
              placeholder={["Par exemple : Février", "Par exemple : Un samedi de mars"][i] ?? ""}
              maxLength={60}
              autoComplete="off"
              {...wrong(`${ids}-period-${p.key}`)}
              className={inputClass}
            />
            {periods.length > 1 && (
              <button type="button" onClick={() => remove(p.key)} aria-label={`Retirer la période ${i + 1}${p.text ? `, ${p.text}` : ""}`} className={`inline-flex size-11 flex-none items-center justify-center rounded-full text-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
                <span aria-hidden="true">×</span>
              </button>
            )}
          </div>
        ))}
        {periods.length < MAX_PERIODS && (
          <button id={`${ids}-add`} type="button" onClick={add} className={`${plain} self-start border-dashed`}>
            Ajouter une période
          </button>
        )}
      </fieldset>
      <div className="flex flex-col gap-1.5">
        <label className={labelClass}>
          Prix par personne, en euros TVAC
          <input id={`${ids}-price`} value={price} onChange={(e) => setPrice(e.target.value)} readOnly={priceKept} inputMode="decimal" autoComplete="off" {...wrong(`${ids}-price`)} className={`${inputClass} max-w-40 font-normal read-only:bg-survol-liste`} />
        </label>
        <p className="m-0 text-sm text-texte-discret">{priceKept ? "Des personnes ont déjà répondu sur ce prix : il ne change plus." : "Laisse vide pour ne pas parler du prix."}</p>
      </div>
      {refusal && (
        <p id={`${ids}-refusal`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {refusal.text}
        </p>
      )}
      <Refusal error={write.error} />
      <div className="flex flex-wrap items-center justify-end gap-2">
        {onCancel && (
          <button type="button" onClick={onCancel} className={quiet}>
            Annuler
          </button>
        )}
        <button type="submit" aria-disabled={write.isPending} className={`${createButton} min-h-11! aria-disabled:cursor-wait aria-disabled:opacity-60`}>
          {submit}
        </button>
      </div>
    </form>
  );
}
