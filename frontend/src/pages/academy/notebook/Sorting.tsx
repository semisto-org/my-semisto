import { useRef, useState } from "react";
import { Link } from "react-router";
import { useIdeaGesture, useIdeasSorting, type IdeasSorting, type IdeaToSort } from "../../../api/academyIdeas";
import { card as cardClass, focus, useLens } from "../AcademyLayout";
import { answers, ConfirmDialog, NotebookScreen, pathOf, plain, plural, Refusal, screenTitle, sectionTitle, textLink } from "./parts";

// Sorting the notebook: gather the ideas noted several times, give a theme to the
// others in one tap, and set aside what is not an activity. Setting aside deletes
// nothing; gathering asks first, because the copies leave the notebook.
export function Sorting() {
  const lens = useLens();
  const query = useIdeasSorting(lens === true);
  return (
    <NotebookScreen trail={[{ label: "Idées", to: "/academy/ideas" }, { label: "Trier le carnet" }]} lens={lens} query={query}>
      {query.data && <Page d={query.data} />}
    </NotebookScreen>
  );
}

const day = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(iso));

function Page({ d }: { d: IdeasSorting }) {
  const gesture = useIdeaGesture();
  const title = useRef<HTMLHeadingElement>(null);
  const [done, setDone] = useState("");
  const [keeping, setKeeping] = useState<{ idea: IdeaToSort; others: IdeaToSort[] } | null>(null);
  const [deleting, setDeleting] = useState<IdeaToSort | null>(null);

  // The row leaves: the focus goes to the one that takes its place, else to the title.
  const act = (g: Parameters<typeof gesture.mutate>[0], message: string, from: HTMLElement | null) => {
    if (gesture.isPending) return;
    const rows = [...document.querySelectorAll<HTMLElement>("[data-sort-row]")];
    const row = from?.closest<HTMLElement>("[data-sort-row]");
    const next = row ? (rows[rows.indexOf(row) + 1] ?? rows[rows.indexOf(row) - 1]) : undefined;
    const nextKey = next?.dataset.sortRow;
    gesture.mutate(g, {
      onSuccess: () => {
        setKeeping(null);
        setDeleting(null);
        setDone(message);
        requestAnimationFrame(() => {
          const target = nextKey ? document.querySelector<HTMLElement>(`[data-sort-row="${nextKey}"] a`) : null;
          (target ?? title.current)?.focus();
        });
      },
    });
  };
  const nothing = d.duplicates.length + d.without_theme.length === 0;

  return (
    <>
      <header>
        <h1 ref={title} tabIndex={-1} className={screenTitle}>
          Trier le carnet
        </h1>
        <p className="m-0 mt-1 text-[17px] text-texte-discret">{nothing ? "Tout est rangé." : "Ce qui reste dans la réserve se retrouve plus vite."}</p>
      </header>
      <p role="status" className="m-0 text-[15px] font-bold text-ton-succes empty:sr-only">
        {done}
      </p>
      {!keeping && !deleting && <Refusal error={gesture.error} />}

      {d.duplicates.length > 0 && (
        <section aria-labelledby="sort-duplicates" className="flex flex-col gap-4">
          <div>
            <h2 id="sort-duplicates" className={sectionTitle}>
              Notées plusieurs fois
            </h2>
            <p className="m-0 mt-1 text-[15px] text-texte-discret">Choisis la fiche à garder : elle reprend les notes et les réponses des autres.</p>
          </div>
          {d.duplicates.map((group) => (
            <ul key={group.ideas.map((i) => i.id).join("-")} className={`${cardClass} m-0 list-none px-[18px] py-1 sm:px-6 sm:py-2`}>
              {group.ideas.map((idea) => (
                <li key={idea.id} className="flex flex-col items-start justify-between gap-x-5 gap-y-2 border-b sm:flex-row sm:items-center border-encre/10 py-3 last:border-0">
                  <Title idea={idea} detail={[`Notée le ${day(idea.created_at)}`, idea.answered > 0 ? answers(idea.answered) : null].filter(Boolean).join(", ")} />
                  <button type="button" aria-haspopup="dialog" onClick={() => setKeeping({ idea, others: group.ideas.filter((i) => i.id !== idea.id) })} className={plain}>
                    Garder celle-ci<span className="sr-only"> « {idea.title} », notée le {day(idea.created_at)}</span>
                  </button>
                </li>
              ))}
            </ul>
          ))}
        </section>
      )}

      {d.without_theme.length > 0 && (
        <section aria-labelledby="sort-themes" className="flex flex-col gap-4">
          <div>
            <h2 id="sort-themes" className={sectionTitle}>
              Sans thème
            </h2>
            <p className="m-0 mt-1 text-[15px] text-texte-discret">{plural(d.without_theme.length, "idée à ranger", "idées à ranger")}, d'un clic.</p>
          </div>
          <ul className={`${cardClass} m-0 list-none px-[18px] py-1 sm:px-6 sm:py-2`}>
            {d.without_theme.map((idea) => (
              <li key={idea.id} data-sort-row={idea.id} className="flex flex-col gap-2.5 border-b border-encre/10 py-3.5 last:border-0">
                <Title idea={idea} />
                <div role="group" aria-label={`Ranger « ${idea.title} »`} className="flex flex-wrap items-center gap-2">
                  {d.themes.map((t) => (
                    <button
                      key={t.key}
                      type="button"
                      aria-disabled={gesture.isPending}
                      onClick={(e) => act({ gesture: "write", id: idea.id, body: { theme: t.key } }, `« ${idea.title} » est rangée dans ${t.label}.`, e.currentTarget)}
                      className={`min-h-11 rounded-full border border-encre/18 bg-white px-[15px] text-[14.5px] font-bold text-encre-douce hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`}
                    >
                      {t.label}
                    </button>
                  ))}
                  <button
                    type="button"
                    aria-disabled={gesture.isPending}
                    onClick={(e) => act({ gesture: "write", id: idea.id, body: { stage: "set_aside" } }, `« ${idea.title} » est mise de côté.`, e.currentTarget)}
                    className={`${textLink} sm:ml-auto`}
                  >
                    Ce n'est pas une activité
                  </button>
                </div>
              </li>
            ))}
          </ul>
        </section>
      )}

      {d.set_aside.length > 0 && (
        <section aria-labelledby="sort-aside" className="flex flex-col gap-4">
          <div>
            <h2 id="sort-aside" className={sectionTitle}>
              Mises de côté
            </h2>
            <p className="m-0 mt-1 text-[15px] text-texte-discret">Des notes qui ne sont pas des activités. Rien n'est supprimé sans toi.</p>
          </div>
          <ul className={`${cardClass} m-0 list-none px-[18px] py-1 sm:px-6 sm:py-2`}>
            {d.set_aside.map((idea) => (
              <li key={idea.id} className="flex flex-col justify-between gap-x-5 border-b border-encre/10 py-2.5 sm:flex-row sm:items-center last:border-0">
                <Title idea={idea} />
                <span className="flex gap-5">
                  <button type="button" onClick={() => act({ gesture: "write", id: idea.id, body: { stage: "reserve" } }, `« ${idea.title} » est de retour en réserve.`, null)} className={textLink}>
                    Remettre en réserve<span className="sr-only"> « {idea.title} »</span>
                  </button>
                  <button type="button" aria-haspopup="dialog" onClick={() => setDeleting(idea)} className={`${textLink} text-alerte!`}>
                    Supprimer<span className="sr-only"> « {idea.title} »</span>
                  </button>
                </span>
              </li>
            ))}
          </ul>
        </section>
      )}

      {nothing && (
        <Link to="/academy/ideas" className={`${plain} self-start`}>
          Retour aux idées
        </Link>
      )}

      {keeping && (
        <ConfirmDialog
          title="Garder cette fiche ?"
          text={`« ${keeping.idea.title} », notée le ${day(keeping.idea.created_at)}, reprend les notes et les réponses de ${keeping.others.length > 1 ? `${keeping.others.length} autres fiches, qui quittent` : "l'autre fiche, qui quitte"} le carnet. On ne peut pas revenir en arrière.`}
          confirm="Garder celle-ci"
          error={gesture.error}
          busy={gesture.isPending}
          onClose={() => {
            gesture.reset();
            setKeeping(null);
          }}
          onConfirm={() => act({ gesture: "merge", id: keeping.idea.id, idea_ids: keeping.others.map((i) => i.id) }, `« ${keeping.idea.title} » n'a plus qu'une fiche.`, null)}
        />
      )}
      {deleting && (
        <ConfirmDialog
          danger
          title="Supprimer cette note ?"
          text={`« ${deleting.title} » quitte le carnet pour de bon.`}
          confirm="Supprimer"
          error={gesture.error}
          busy={gesture.isPending}
          onClose={() => {
            gesture.reset();
            setDeleting(null);
          }}
          onConfirm={() => act({ gesture: "delete", id: deleting.id }, `« ${deleting.title} » est supprimée.`, null)}
        />
      )}
    </>
  );
}

function Title({ idea, detail }: { idea: IdeaToSort; detail?: string }) {
  return (
    <div className="min-w-0 flex-auto sm:flex-1">
      <h3 className="m-0 text-base font-bold leading-snug">
        <Link to={pathOf(idea.url)} className={`text-encre no-underline [overflow-wrap:anywhere] hover:underline ${focus}`}>
          {idea.title}
        </Link>
      </h3>
      {idea.preview && <p className="m-0 line-clamp-2 text-sm text-texte-discret">{idea.preview}</p>}
      {detail && <p className="m-0 text-sm text-texte-discret">{detail}</p>}
    </div>
  );
}
