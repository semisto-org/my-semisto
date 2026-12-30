import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useSemosGuide, useSemosGuideChapter, type GuideChapterLink, type SemosGuideChapter as Chapter } from "../../api/mySemosGuide";
import { amount } from "../../lib/semos";
import { Failure, initialFailure, type RemindableQuery } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { Articles } from "./SemosCharter";

// Le guide des Semos v2, d'après l'écran My Semisto
// (app/views/my_semisto/semos_guide/index.html.erb et show.html.erb) : le
// sommaire et la recherche, puis un chapitre par page avec « Pour toi », la
// charte, la table des débouchés, le journal ou la FAQ, et la navigation entre
// chapitres. Tout le texte vient du serveur, avec les valeurs de la règle en
// vigueur.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const linkClass = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const fieldClass =
  "min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune";
const sectionTitleClass = "m-0 text-xl font-black text-encre";
const soonBadgeClass = "ml-1 inline-flex items-center rounded-full bg-tuile-ble px-2 py-0.5 align-middle text-xs font-bold text-ton-attention";

const QUERY_MAX = 100;

// Un premier chargement refusé ou en échec. Le « Réessayer » est celui de
// `ui/Echec` : il reste monté pendant le nouvel essai, le focus avec lui.
function Unavailable({ code, query, quoi: what }: { code: string | null; query: RemindableQuery; quoi: string }) {
  if (code === "asbl_members_only") return <p className={`${cardClass} m-0 text-encre-douce`}>Cet espace est réservé aux membres de l'association.</p>;
  if (code === "not_open")
    return (
      <section className={`${cardClass} flex flex-col gap-3`} data-testid="semos-guide-not-open">
        <p className="m-0 text-encre-douce">Les Semos ne sont pas encore ouverts. Tu pourras activer ton portefeuille ici dès leur lancement.</p>
        <p className="m-0">
          <Link to="/semos" className={linkClass}>
            Aller à Mes Semos
          </Link>
        </p>
      </section>
    );
  return <Failure quoi={what} query={query} testId="semos-guide-echec" />;
}

export function SemosGuide() {
  const [params, setParams] = useSearchParams();
  const q = (params.get("q") ?? "").trim().slice(0, QUERY_MAX);
  const query = useSemosGuide(q);
  const [input, setInput] = useState(q);
  const title = useRef<HTMLHeadingElement>(null);
  const results = useRef<HTMLParagraphElement>(null);
  // L'adresse change (retour arrière, « Revenir au sommaire ») : le champ suit.
  useEffect(() => setInput(q), [q]);
  const d = query.data;
  const code = query.error instanceof ApiError ? query.error.code : null;
  // Le focus va au titre à l'arrivée du guide (ou de son échec), et y revient
  // quand « Réessayer » a réussi et que le bouton s'en va.
  useFocusToArrival(d ? "guide" : initialFailure(query) ? "echec" : null, title);
  // Le compte des résultats prend le focus quand la réponse à CETTE recherche arrive.
  const expected = useRef<string | null>(null);
  useEffect(() => {
    if (expected.current !== null && d && !query.isPlaceholderData && d.query === expected.current) {
      expected.current = null;
      results.current?.focus();
    }
  }, [d, query.isPlaceholderData]);

  const search = (e: FormEvent) => {
    e.preventDefault();
    const text = input.trim().slice(0, QUERY_MAX);
    expected.current = text || null;
    setParams(text ? { q: text } : {});
  };

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: "Mes Semos", to: "/semos" }, { libelle: "Le guide des Semos" }]} />
      <header className="flex flex-col gap-1">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Le guide des Semos
        </h1>
        <p className="m-0 text-encre-douce">
          Tout ce qu'il faut savoir pour gagner, dépenser et faire circuler les Semos. Les chiffres de ce guide sont ceux qui s'appliquent aujourd'hui : ils se mettent à
          jour d'eux-mêmes quand les règles changent.
        </p>
      </header>

      <form role="search" onSubmit={search} className="flex items-center gap-2">
        <label htmlFor="semos-guide-q" className="sr-only">
          Chercher dans le guide
        </label>
        <input
          id="semos-guide-q"
          type="search"
          value={input}
          maxLength={QUERY_MAX}
          autoComplete="off"
          placeholder="Chercher dans le guide"
          onChange={(e) => setInput(e.target.value)}
          className={fieldClass}
          data-testid="semos-guide-search"
        />
        <button type="submit" className={`${buttonClass} flex-none bg-encre text-white`}>
          Chercher
        </button>
      </form>

      {!d && initialFailure(query) ? (
        <Unavailable code={code} quoi="le guide" query={query} />
      ) : !d ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du guide…
        </p>
      ) : d.results && d.query ? (
        <section aria-labelledby="t-resultats" className={`${cardClass} flex flex-col gap-1 p-3`} data-testid="semos-guide-results">
          <h2 id="t-resultats" className="sr-only">
            Résultats
          </h2>
          <p ref={results} tabIndex={-1} className="m-0 px-3 pt-2 text-sm text-encre-douce focus:outline-none">
            {d.results.length === 0
              ? `Aucun chapitre ne parle de « ${d.query} ».`
              : d.results.length === 1
                ? `Un chapitre parle de « ${d.query} ».`
                : `${d.results.length} chapitres parlent de « ${d.query} ».`}
          </p>
          {d.results.length > 0 && <TableOfContents chapitres={d.results} ordered={false} />}
          <p className="m-0 px-3 pb-2 text-sm">
            <Link to="/semos/guide" className={linkClass}>
              Revenir au sommaire
            </Link>
          </p>
        </section>
      ) : (
        <section aria-labelledby="t-sommaire" className={`${cardClass} flex flex-col gap-1 p-3`} data-testid="semos-guide-toc">
          <h2 id="t-sommaire" className={`${sectionTitleClass} px-3 pt-2`}>
            Sommaire
          </h2>
          <TableOfContents chapitres={d.chapters} ordered />
        </section>
      )}
    </div>
  );
}

function TableOfContents({ chapitres: chapters, ordered }: { chapitres: GuideChapterLink[]; ordered: boolean }) {
  const items = chapters.map((c) => (
    <li key={c.key}>
      <Link
        to={`/semos/guide/${c.key}`}
        className="group flex items-start gap-4 rounded-xl px-3 py-3 no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune"
        data-testid="semos-guide-toc-item"
      >
        <span aria-hidden="true" className="flex h-8 w-8 flex-none items-center justify-center rounded-lg bg-tuile-lavande text-sm font-bold tabular-nums text-prune">
          {c.number}
        </span>
        <span className="min-w-0 flex-1">
          <span className="block font-bold text-encre group-hover:text-prune">
            <span className="sr-only">Chapitre {c.number} : </span>
            {c.title}
          </span>
          <span className="mt-0.5 block text-sm text-texte-discret">{c.summary}</span>
        </span>
        <span aria-hidden="true" className="mt-1 flex-none text-texte-discret group-hover:text-prune">
          ›
        </span>
      </Link>
    </li>
  ));
  return ordered ? <ol className="m-0 list-none p-0">{items}</ol> : <ul className="m-0 list-none p-0">{items}</ul>;
}

export function SemosGuideChapter() {
  const { chapter = "" } = useParams();
  const query = useSemosGuideChapter(chapter);
  const title = useRef<HTMLHeadingElement>(null);
  const c = query.data;
  const code = query.error instanceof ApiError ? query.error.code : null;
  const failure = initialFailure(query);
  // Un chapitre ouvert (y compris le suivant ou le précédent) : le focus va à son titre.
  useFocusToArrival(c ? `chapitre-${c.key}` : failure ? `echec-${chapter}` : null, title);

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: "Mes Semos", to: "/semos" },
          { libelle: "Le guide des Semos", to: "/semos/guide" },
          { libelle: c?.title ?? (code === "not_found" ? "Chapitre introuvable" : "Chapitre") },
        ]}
      />
      {!c && !failure ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du chapitre…
        </p>
      ) : !c && code === "not_found" ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
            Chapitre introuvable
          </h1>
          <p className="m-0">
            <Link to="/semos/guide" className={linkClass}>
              Revenir au sommaire
            </Link>
          </p>
        </>
      ) : !c ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
            Le guide des Semos
          </h1>
          <Unavailable code={code} quoi="ce chapitre" query={query} />
        </>
      ) : (
        <article className="flex flex-col gap-5" data-testid="semos-guide-chapter">
          <header className="flex flex-col gap-1">
            <p className="m-0 text-[13px] font-bold uppercase tracking-[.12em] text-texte-discret">Chapitre {c.number}</p>
            <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
              {c.title}
            </h1>
            <p className="m-0 text-encre-douce">{c.summary}</p>
          </header>
          <ForYou c={c} />
          <section aria-label={c.title} className={`${cardClass} flex flex-col gap-4 text-base leading-relaxed text-encre`}>
            {c.paragraphs.map((p, i) => (
              <p key={i} className="m-0" data-testid="semos-guide-paragraph">
                {p.text}
                {p.soon && <span className={soonBadgeClass}>Pas encore en service</span>}
              </p>
            ))}
            <Extra c={c} />
          </section>
          <nav aria-label="Chapitres du guide" className="grid gap-3 sm:grid-cols-2">
            {c.previous ? (
              <Link to={`/semos/guide/${c.previous.key}`} className={`${cardClass} flex flex-col p-4 no-underline hover:border-prune focus-visible:outline-2 focus-visible:outline-prune`} data-testid="semos-guide-previous">
                <span className="text-xs text-texte-discret">‹ Chapitre précédent</span>
                <span className="mt-1 font-bold text-encre">{c.previous.title}</span>
              </Link>
            ) : (
              <span className="hidden sm:block" />
            )}
            {c.next && (
              <Link to={`/semos/guide/${c.next.key}`} className={`${cardClass} flex flex-col items-end p-4 text-right no-underline hover:border-prune focus-visible:outline-2 focus-visible:outline-prune`} data-testid="semos-guide-next">
                <span className="text-xs text-texte-discret">Chapitre suivant ›</span>
                <span className="mt-1 font-bold text-encre">{c.next.title}</span>
              </Link>
            )}
          </nav>
        </article>
      )}
    </div>
  );
}

// « Pour toi » : ce que le chapitre veut dire pour le membre. Sans portefeuille,
// une invitation à l'activer.
function ForYou({ c }: { c: Chapter }) {
  if (c.personal.length === 0 && !c.invite_to_activate) return null;
  return (
    <aside aria-labelledby="t-pour-toi" className="rounded-r-xl border-l-4 border-prune bg-tuile-lavande px-4 py-3 text-sm text-encre" data-testid="semos-guide-personal">
      <h2 id="t-pour-toi" className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">
        Pour toi
      </h2>
      {c.personal.map((row, i) => (
        <p key={i} className="m-0 mt-1">
          {row}
        </p>
      ))}
      {c.invite_to_activate && (
        <>
          <p className="m-0 mt-1">Ton portefeuille n'est pas encore ouvert.</p>
          <p className="m-0 mt-1">
            <Link to="/semos/charter" className={linkClass}>
              Activer mon portefeuille
            </Link>
          </p>
        </>
      )}
    </aside>
  );
}

function Extra({ c }: { c: Chapter }) {
  if (c.charter)
    return (
      <>
        <h2 className={`${sectionTitleClass} pt-2`}>{c.charter.title}</h2>
        <Articles articles={c.charter.articles} />
      </>
    );
  if (c.outlets)
    return c.outlets.length === 0 ? (
      <p className="m-0 text-texte-discret" data-testid="semos-guide-outlets-empty">
        Aucun pôle ne propose encore de débouché en Semos : ce tableau se remplira dès qu'un pôle en ouvrira un.
      </p>
    ) : (
      <>
        <div className="-mx-5 overflow-x-auto px-5" role="region" aria-label="Les débouchés en Semos" tabIndex={0}>
          <table className="w-full min-w-[480px] text-sm" data-testid="semos-guide-outlets">
            <caption className="sr-only">Les débouchés en Semos</caption>
            <thead>
              <tr className="border-b border-encre/10 text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                <th scope="col" className="py-2 pr-3">
                  Débouché
                </th>
                <th scope="col" className="py-2 pr-3">
                  Pôle
                </th>
                <th scope="col" className="py-2 pr-3 text-right">
                  Semos
                </th>
                <th scope="col" className="py-2">
                  Plafond
                </th>
              </tr>
            </thead>
            <tbody>
              {c.outlets.map((o) => (
                <tr key={o.id} className="border-b border-encre/10" data-testid="semos-guide-outlet">
                  <td className="py-2 pr-3 font-semibold text-encre">{o.title}</td>
                  <td className="py-2 pr-3 text-encre-douce">{o.pole}</td>
                  <td className="py-2 pr-3 text-right tabular-nums text-encre">{amount(o.price_cents)}</td>
                  <td className="py-2 text-encre-douce">{o.limits}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <p className="m-0">
          <Link to="/marketplace?filter=semisto" className={linkClass}>
            Dépenser mes Semos dans la marketplace
          </Link>
        </p>
      </>
    );
  if (c.journal)
    return (
      <>
        <p className="m-0">Chaque changement de règle est daté ici. Une règle ne se corrige jamais : on en pose une nouvelle, à une date annoncée.</p>
        {c.journal.length === 0 ? (
          <p className="m-0 text-texte-discret">Aucun changement pour l'instant.</p>
        ) : (
          <ol className="m-0 list-none p-0">
            {c.journal.map((e, i) => (
              <li key={i} className="border-b border-encre/10 py-3 last:border-b-0" data-testid="semos-guide-journal-entry">
                <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">
                  <time dateTime={e.date}>{e.date_text}</time>
                  {e.upcoming && <span className={`${soonBadgeClass} normal-case tracking-normal`}>à venir</span>}
                </p>
                {e.lines.map((l, j) => (
                  <p key={j} className="m-0 mt-1">
                    {l}
                  </p>
                ))}
              </li>
            ))}
          </ol>
        )}
      </>
    );
  if (c.questions)
    return (
      <div>
        {c.questions.map((q, i) => (
          <details key={i} className="group border-b border-encre/10 py-3 last:border-b-0" data-testid="semos-guide-question">
            <summary className="flex min-h-11 cursor-pointer list-none items-start gap-2 font-bold text-encre focus-visible:outline-2 focus-visible:outline-prune">
              <span aria-hidden="true" className="mt-0.5 flex-none text-texte-discret transition group-open:rotate-90">
                ›
              </span>
              <span>{q.question}</span>
            </summary>
            <p className="m-0 mt-2 pl-6">{q.answer}</p>
          </details>
        ))}
      </div>
    );
  return null;
}
