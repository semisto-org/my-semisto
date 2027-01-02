import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useLocation, useSearchParams } from "react-router";
import { useIdeaGesture, useIdeas, type Idea, type Ideas as IdeaData } from "../../../api/academyIdeas";
import { Avatar } from "../../../ui/Avatar";
import { Icon } from "../../../ui/Icon";
import { AcademyFrame, AppLink, card as cardClass, createButton, focus, useLens } from "../AcademyLayout";
import { answers, inputClass, pathOf, plain, plural, questionTitle, Refusal, sectionTitle, SevenBar, StartButton, textLink } from "./parts";

// Academy › Idées (Michael, 2027-01-02): from a drawer of notes to the place where an
// activity takes shape. Note an idea in one line; work on three at a time, each with
// its next question; find the others in the reserve, the most complete first; and see
// those that became activities. The card of an idea is `IdeaPage`.
export function Ideas() {
  const lens = useLens();
  const [params] = useSearchParams();
  const query = useIdeas(params, lens === true);

  return (
    <AcademyFrame section="Idées" tab="ideas" lens={lens} query={query}>
      {(d) => <Page d={d} loading={query.isPlaceholderData} />}
    </AcademyFrame>
  );
}

const withoutAccents = (text: string) =>
  text
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

// Les mots cherchés, surlignés sans tenir compte des accents ni de la casse
// (v1 : `highlight_unaccented`). Un caractère accentué garde sa place : on
// compare lettre à lettre la version sans accents.
export function highlight(text: string, words: string[]): ReactNode {
  const needles = words.map((m) => withoutAccents(m.trim())).filter(Boolean);
  if (needles.length === 0) return text;
  const flat = [...text].map((c) => withoutAccents(c) || c);
  const mark = new Array<boolean>(flat.length).fill(false);
  const aplati = flat.join("");
  // Les index de `aplati` → les index des caractères d'origine.
  const origin: number[] = [];
  flat.forEach((p, i) => [...p].forEach(() => origin.push(i)));
  for (const a of needles) {
    let i = aplati.indexOf(a);
    while (i >= 0) {
      for (let k = i; k < i + a.length; k++) mark[origin[k]!] = true;
      i = aplati.indexOf(a, i + a.length);
    }
  }
  const chunks: ReactNode[] = [];
  const letters = [...text];
  let start = 0;
  for (let i = 1; i <= letters.length; i++) {
    if (i === letters.length || mark[i] !== mark[start]) {
      const end = letters.slice(start, i).join("");
      chunks.push(
        mark[start] ? (
          <mark key={start} className="rounded-sm bg-tuile-ble text-encre">
            {end}
          </mark>
        ) : (
          end
        ),
      );
      start = i;
    }
  }
  return chunks;
}

const SHOWN = 8;

function Page({ d, loading }: { d: IdeaData; loading: boolean }) {
  const { duplicates, without_theme: withoutTheme, set_aside: setAside } = d.sorting;
  return (
    <>
      <Capture />
      {d.total === 0 && (
        <div className={`${cardClass} p-6`}>
          <h2 className={sectionTitle}>Aucune idée pour l'instant</h2>
          <p className="mb-0 mt-2 text-encre-douce">Les formations, visites et rencontres qu'on aimerait monter un jour, avant qu'elles ne se perdent.</p>
        </div>
      )}

      {d.total > 0 && (
        <section aria-labelledby="ideas-in-progress" className="flex flex-col gap-4">
          <div>
            <h2 id="ideas-in-progress" className={sectionTitle}>
              En chantier
            </h2>
            <p className="m-0 mt-1 text-[15px] text-texte-discret">Trois idées à la fois au maximum, pour que chacune aboutisse.</p>
          </div>
          {d.in_progress.length > 0 ? (
            <ul className="m-0 grid list-none gap-5 p-0 md:grid-cols-2 lg:grid-cols-3">
              {d.in_progress.map((idea) => (
                <InProgress key={idea.id} idea={idea} />
              ))}
            </ul>
          ) : (
            <p className="m-0 rounded-[18px] border border-dashed border-encre/25 px-5 py-6 text-encre-douce">Rien en chantier. Choisis « Creuser » sur une idée de la réserve pour commencer.</p>
          )}
        </section>
      )}

      {(duplicates > 0 || withoutTheme > 0) && (
        <section aria-labelledby="ideas-sorting" className="flex flex-col gap-3.5 rounded-[18px] bg-tuile-ble px-5 py-4 sm:flex-row sm:items-center">
          <div className="min-w-0 flex-1">
            <h2 id="ideas-sorting" className="m-0 text-base font-black text-encre">
              Le carnet a besoin d'un tri
            </h2>
            <p className="m-0 mt-0.5 text-[15px] text-encre-douce">{sortingText(duplicates, withoutTheme)}</p>
          </div>
          <Link to="/academy/ideas/sorting" className={plain}>
            Trier les notes
          </Link>
        </section>
      )}

      {d.reserve_total > 0 && <Reserve d={d} loading={loading} />}

      {d.launched.length > 0 && (
        <section aria-labelledby="ideas-launched" className="flex flex-col gap-4">
          <div>
            <h2 id="ideas-launched" className={sectionTitle}>
              Devenues des activités
            </h2>
            <p className="m-0 mt-1 text-[15px] text-texte-discret">Leur fiche reste ici, pour les refaire.</p>
          </div>
          <ul className={`${cardClass} m-0 list-none px-[18px] py-1 sm:px-6 sm:py-2`}>
            {d.launched.map((idea) => (
              <li key={idea.id} className="flex flex-wrap items-center justify-between gap-x-5 gap-y-1 border-b border-encre/10 py-3 last:border-0">
                <Title idea={idea} words={[]} />
                <span className="flex flex-wrap gap-x-4">
                  {idea.sessions.map((s) => (
                    <AppLink key={s.id} url={s.url} className={textLink}>
                      {s.starts_on ? `Session du ${day(s.starts_on)}` : "Session sans date"}
                    </AppLink>
                  ))}
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}

      {setAside > 0 && duplicates === 0 && withoutTheme === 0 && (
        <Link to="/academy/ideas/sorting" className={`${textLink} self-start`}>
          {plural(setAside, "note mise de côté", "notes mises de côté")}
        </Link>
      )}
    </>
  );
}

const day = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`)).replace(/^1 /, "1er ");

function sortingText(duplicates: number, withoutTheme: number): string {
  const first = duplicates > 0 ? plural(duplicates, "idée est notée plusieurs fois", "idées sont notées plusieurs fois") : "";
  const second = withoutTheme > 0 ? plural(withoutTheme, "attend un thème", "attendent un thème") : "";
  return `${[first, second].filter(Boolean).join(", et ")}.`;
}

// One line, and the idea is kept. « Nouvelle idée » of before leads here.
function Capture() {
  const [title, setTitle] = useState("");
  const [noted, setNoted] = useState<{ id: number; title: string } | null>(null);
  const gesture = useIdeaGesture();
  const field = useRef<HTMLInputElement>(null);
  const asked = useLocation().pathname.endsWith("/ideas/new");
  useEffect(() => {
    if (asked) field.current?.focus();
  }, [asked]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (gesture.isPending) return;
    if (!title.trim()) return field.current?.focus();
    setNoted(null);
    gesture.mutate(
      { gesture: "note", title: title.trim() },
      {
        onSuccess: (r) => {
          setTitle("");
          if (r) setNoted(r.idea);
          field.current?.focus();
        },
      },
    );
  };
  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-2">
      <div className="flex items-center gap-2.5">
        {/* The short wording is for a phone, where the long one would be cut. */}
        <input
          ref={field}
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          aria-label="Nouvelle idée"
          placeholder={typeof window.matchMedia === "function" && window.matchMedia("(max-width: 639px)").matches ? "Une idée ? Écris-la en une ligne" : "Une idée d'activité ? Écris-la en une ligne, on la creusera plus tard"}
          autoComplete="off"
          maxLength={250}
          className={inputClass}
        />
        <button type="submit" aria-disabled={gesture.isPending} className={`${createButton} min-h-[46px]! px-[18px] aria-disabled:opacity-60`}>
          Noter
        </button>
      </div>
      <p role="status" className="m-0 text-[15px] text-encre empty:sr-only">
        {noted && (
          <>
            « {noted.title} » est dans la réserve.{" "}
            <Link to={`/academy/ideas/${noted.id}`} className={`font-bold text-prune underline underline-offset-[3px] ${focus}`}>
              Ouvrir sa fiche
            </Link>
          </>
        )}
      </p>
      <Refusal error={gesture.error} />
    </form>
  );
}

function InProgress({ idea }: { idea: Idea }) {
  return (
    <li className={`${cardClass} flex min-w-0 flex-col gap-3.5 px-[22px] py-5`} data-testid="idea-in-progress">
      <div className="flex flex-col gap-0.5">
        {idea.type && <span className="text-sm font-bold text-prune">{idea.type}</span>}
        <h3 className="m-0 text-xl font-black leading-tight text-encre [overflow-wrap:anywhere]">{idea.title}</h3>
      </div>
      <div className="flex flex-col gap-1.5">
        <SevenBar count={idea.answered} />
        <span className="text-sm text-texte-discret">{answers(idea.answered)}</span>
      </div>
      <div className="flex flex-col gap-0.5 rounded-[14px] bg-[#f6f2ea] px-3.5 py-3">
        <span className="text-[13px] text-texte-discret">{idea.next_question ? "Prochaine question" : "Tout est prêt"}</span>
        <span className="text-base font-bold text-encre">{idea.next_question ? questionTitle(idea.next_question) : "Il ne reste que la date"}</span>
      </div>
      <div className="mt-auto flex flex-wrap items-center justify-between gap-x-3">
        <p className="m-0 flex min-h-7 min-w-0 items-center gap-2 text-sm font-bold text-encre-douce">
          {idea.owner ? (
            <>
              <Avatar name={idea.owner.name} size={28} />
              <span className="sr-only">Portée par </span>
              {idea.owner.first_name}
            </>
          ) : (
            <span className="font-normal text-texte-discret">Personne ne la porte encore</span>
          )}
        </p>
        <p className={`m-0 flex min-h-7 items-center gap-1.5 text-sm font-bold ${idea.interested === null ? "text-texte-discret" : "text-encre"}`}>
          <span aria-hidden="true" className={idea.interested === null ? undefined : "text-prune"}>
            <Icon name="contacts" size={16} />
          </span>
          {idea.interested === null ? "Pas encore testé" : plural(idea.interested, "intéressé·e", "intéressé·es")}
        </p>
      </div>
      <Link to={pathOf(idea.url)} className={plain}>
        Continuer<span className="sr-only"> « {idea.title} »</span>
      </Link>
    </li>
  );
}

function Title({ idea, words }: { idea: Idea; words: string[] }) {
  return (
    <div className="min-w-0">
      <h3 className="m-0 text-base font-bold leading-snug">
        <Link to={pathOf(idea.url)} className={`text-encre no-underline [overflow-wrap:anywhere] hover:underline ${focus}`}>
          {highlight(idea.title, words)}
        </Link>
      </h3>
      {idea.preview && <p className="m-0 truncate text-sm text-texte-discret">{highlight(idea.preview, words)}</p>}
    </div>
  );
}

function Reserve({ d, loading }: { d: IdeaData; loading: boolean }) {
  const [params, setParams] = useSearchParams();
  const [all, setAll] = useState(false);
  const list = useRef<HTMLUListElement>(null);
  const filtered = Boolean(d.filters.q || d.filters.theme);
  const rows = all ? d.reserve : d.reserve.slice(0, SHOWN);
  const more = d.reserve.length - rows.length;

  const set = (key: string, value: string) => {
    setAll(false);
    setParams(
      (before) => {
        const p = new URLSearchParams(before);
        if (value) p.set(key, value);
        else p.delete(key);
        return p;
      },
      { replace: true },
    );
  };
  const theme = params.get("theme") ?? "";
  const chip = (key: string, label: string) => (
    <button
      key={key}
      type="button"
      aria-pressed={theme === key}
      onClick={() => set("theme", key)}
      className={`min-h-11 rounded-full border px-[15px] text-[14.5px] font-bold ${theme === key ? "border-encre bg-encre text-white" : "border-encre/18 bg-white text-encre-douce hover:bg-survol-liste"} ${focus}`}
    >
      {label}
    </button>
  );

  return (
    <section aria-labelledby="ideas-reserve" className="flex flex-col gap-4">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h2 id="ideas-reserve" className={sectionTitle}>
            En réserve
          </h2>
          <p role="status" aria-busy={loading} className="m-0 mt-1 text-[15px] text-texte-discret">
            {filtered ? `${plural(d.reserve.length, "idée trouvée", "idées trouvées")} sur ${d.reserve_total}.` : d.reserve_total > 1 ? `${d.reserve_total} idées, les plus avancées en premier.` : "1 idée."}
          </p>
        </div>
        <Search onSearch={(q) => set("q", q)} />
      </div>
      {d.themes.length > 0 && (
        <div role="group" aria-label="Thème" className="flex flex-wrap gap-2">
          {chip("", "Toutes")}
          {d.themes.map((t) => chip(t.key, t.label))}
        </div>
      )}
      {rows.length > 0 ? (
        <ul ref={list} className={`${cardClass} m-0 list-none px-[18px] py-1 sm:px-6 sm:py-2`}>
          {rows.map((idea) => (
            <li
              key={idea.id}
              data-testid="idea-in-reserve"
              className="flex items-center gap-3 border-b border-encre/10 py-[13px] last:border-0 md:grid md:grid-cols-[minmax(0,1.9fr)_190px_130px_104px] md:gap-[18px] md:py-[11px]"
            >
              <div className="min-w-0 flex-1">
                <Title idea={idea} words={d.words} />
                <p className="m-0 text-sm text-texte-discret empty:hidden md:hidden">
                  {[idea.theme, idea.answered > 0 ? answers(idea.answered) : null].filter(Boolean).join(", ")}
                </p>
              </div>
              <span className="hidden text-[15px] text-encre-douce md:block">{idea.theme}</span>
              <span className={`hidden text-sm md:block ${idea.answered > 0 ? "font-bold text-encre" : "text-texte-discret"}`}>{idea.answered > 0 ? answers(idea.answered) : "Pas commencée"}</span>
              <div className="flex flex-none flex-col">
                <StartButton idea={idea} current={d.in_progress} max={d.max_in_progress} />
              </div>
            </li>
          ))}
        </ul>
      ) : (
        <p className={`${cardClass} m-0 p-6 text-encre-douce`}>Aucune idée ne correspond. Essaie un autre mot, ou reviens à « Toutes ».</p>
      )}
      {more > 0 && (
        <button
          type="button"
          onClick={() => {
            setAll(true);
            requestAnimationFrame(() => list.current?.querySelectorAll<HTMLElement>("h3 a")[SHOWN]?.focus());
          }}
          className={`${plain} self-center`}
        >
          {more > 1 ? `Voir les ${more} autres` : "Voir la dernière"}
        </button>
      )}
    </section>
  );
}

// The search starts while typing; the field follows the address (?q=).
function Search({ onSearch }: { onSearch: (q: string) => void }) {
  const [params] = useSearchParams();
  const value = params.get("q") ?? "";
  const [text, setText] = useState(value);
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => setText(value), [value]);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  return (
    <input
      type="search"
      value={text}
      aria-label="Chercher une idée"
      placeholder="Chercher une idée"
      autoComplete="off"
      onChange={(e) => {
        const q = e.target.value;
        setText(q);
        window.clearTimeout(timer.current);
        timer.current = window.setTimeout(() => onSearch(q.trim()), 300);
      }}
      className={`${inputClass} sm:w-[270px]`}
    />
  );
}
