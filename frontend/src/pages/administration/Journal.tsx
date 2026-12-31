import { useEffect, useRef, useState, type FormEvent } from "react";
import { useNavigate, useSearchParams } from "react-router";
import { useJournal, type RecordEvent, type JournalView } from "../../api/administrationSettings";
import { card as cardClass, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { withIt, link as linkClass } from "./SharedRecords";
import { mainButton as mainButtonClass, secondaryButton as secondaryButtonClass, field as fieldClass, label as labelClass, instant } from "./SharedSettings";

// Administratif › Journal des pièces (audit comptable, priorité 1) : chaque
// geste sur une dépense, une recette, un mouvement, une note de frais, un
// exercice ou une déclaration TVA, dans l'ordre, avec qui, quand, par quel
// chemin et ce qui a changé. En lecture seule : il s'écrit tout seul et ne se
// réécrit jamais ; l'écran dit si la chaîne d'empreintes est intacte.

const BASE = "/administration/journal";

export function Journal() {
  const lens = useAdministrationLens();
  const [params] = useSearchParams();
  const query = useJournal(params, lens === true);
  const navigate = useNavigate();
  const results = useRef<HTMLHeadingElement>(null);
  // Après un filtre ou un changement de page, le focus va au titre des
  // résultats, une fois la nouvelle page arrivée.
  const [waiting, setWaiting] = useState<string | null>(null);
  const key = params.toString();
  const arrived = !!query.data && !query.isPlaceholderData;
  useEffect(() => {
    if (waiting !== null && waiting === key && arrived) {
      results.current?.focus();
      setWaiting(null);
    }
  }, [waiting, key, arrived]);
  const go = (changes: Record<string, string | null>) => {
    const url = withIt(BASE, params, changes);
    setWaiting(url.split("?")[1] ?? "");
    navigate(url);
  };

  return (
    <AdministrationFrame<JournalView>
      title="Journal des pièces"
      screen="journal"
      lens={lens}
      query={query}
      notFilter
      subtitle={() => "Chaque geste sur une pièce comptable, dans l'ordre : il ne s'efface pas."}
    >
      {(v) => (
        <div className="flex min-w-0 flex-col gap-6" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {query.isPlaceholderData ? "Mise à jour du journal…" : ""}
          </p>
          <Filters key={JSON.stringify(v.filters)} v={v} go={go} />
          {v.chain.intacte ? (
            <p className="m-0 text-sm text-encre-douce" data-testid="chaine">
              Chaîne d'empreintes intacte : aucune ligne n'a été réécrite.
            </p>
          ) : (
            <p className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur" data-testid="chaine">
              La chaîne d'empreintes est rompue à la ligne n° {v.chain.first_broken} : une ligne du journal a été réécrite hors de My Semisto.
            </p>
          )}
          <section aria-labelledby="journal-resultats" className="flex min-w-0 flex-col gap-3">
            <h2 id="journal-resultats" ref={results} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
              {v.total === 0 ? "Aucun geste" : v.total === 1 ? "1 geste" : `${v.total} gestes`}
              {v.total > v.page.per_page && (
                <span className="ml-2 text-sm font-bold text-texte-discret">
                  {" "}
                  {v.page.offset + 1} à {Math.min(v.page.offset + v.page.per_page, v.total)}
                </span>
              )}
            </h2>
            {v.events.length === 0 ? (
              <p className={`${cardClass} m-0 p-4 text-sm text-encre-douce`} data-testid="journal-vide">
                Aucun geste ne correspond à ces filtres.
              </p>
            ) : (
              <ol className="m-0 flex list-none flex-col gap-2 p-0" data-testid="evenements">
                {v.events.map((ev) => (
                  <li key={ev.id}>
                    <Event ev={ev} />
                  </li>
                ))}
              </ol>
            )}
            {(v.page.previous !== null || v.page.following !== null) && (
              <nav aria-label="Pages du journal" className="flex flex-wrap gap-2">
                {v.page.previous !== null && (
                  <button type="button" onClick={() => go({ offset: v.page.previous ? String(v.page.previous) : null })} className={secondaryButtonClass}>
                    Plus récents
                  </button>
                )}
                {v.page.following !== null && (
                  <button type="button" onClick={() => go({ offset: String(v.page.following) })} className={secondaryButtonClass}>
                    Plus anciens
                  </button>
                )}
              </nav>
            )}
          </section>
        </div>
      )}
    </AdministrationFrame>
  );
}

function Filters({ v, go }: { v: JournalView; go: (c: Record<string, string | null>) => void }) {
  const [f, setF] = useState({ type: v.filters.type ?? "", gesture: v.filters.gesture ?? "", from: v.filters.from ?? "", until: v.filters.until ?? "" });
  const active = Object.values(v.filters).some(Boolean);
  const send = (e: FormEvent) => {
    e.preventDefault();
    go({ ...f, offset: null });
  };
  return (
    <form onSubmit={send} className={`${cardClass} flex flex-col gap-3 p-4`} role="search" aria-label="Filtrer le journal">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <label className={labelClass}>
          Pièce
          <select value={f.type} onChange={(e) => setF({ ...f, type: e.target.value })} className={`${fieldClass} border-filet-champ`}>
            <option value="">Toutes les pièces</option>
            {v.options.types.map((o) => (
              <option key={o.key} value={o.key}>
                {o.label}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          Geste
          <select value={f.gesture} onChange={(e) => setF({ ...f, gesture: e.target.value })} className={`${fieldClass} border-filet-champ`}>
            <option value="">Tous les gestes</option>
            {v.options.gestures.map((o) => (
              <option key={o.key} value={o.key}>
                {o.label}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          Du
          <input type="date" value={f.from} onChange={(e) => setF({ ...f, from: e.target.value })} className={`${fieldClass} border-filet-champ`} />
        </label>
        <label className={labelClass}>
          Au
          <input type="date" value={f.until} onChange={(e) => setF({ ...f, until: e.target.value })} className={`${fieldClass} border-filet-champ`} />
        </label>
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={mainButtonClass}>
          Filtrer
        </button>
        {active && (
          <button
            type="button"
            onClick={() => {
              setF({ type: "", gesture: "", from: "", until: "" });
              go({ type: null, intent: null, since: null, until: null, offset: null });
            }}
            className={secondaryButtonClass}
          >
            Réinitialiser
          </button>
        )}
      </div>
    </form>
  );
}

function Event({ ev }: { ev: RecordEvent }) {
  const record = [ev.record.type_label, ev.record.reference ?? `n° ${ev.record.id}`].join(" ");
  return (
    <article className={`${cardClass} flex flex-col gap-1 p-3 text-sm`} data-testid="evenement" data-action={ev.action}>
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
        <h3 className="m-0 flex flex-wrap items-baseline gap-x-2 text-[15px] font-black text-encre">
          <span>{ev.label}</span>
          <span className="font-normal text-encre-douce">
            {ev.record.url ? (
              <AppLink url={ev.record.url} className={`${linkClass} inline-flex min-h-11 items-center`}>
                {record}
              </AppLink>
            ) : (
              record
            )}
          </span>
        </h3>
        <span className="text-xs tabular-nums text-texte-discret">n° {ev.sequence}</span>
      </div>
      <p className="m-0 text-xs text-texte-discret">{[instant(ev.at_time), ev.who, ev.source, ev.structure].filter(Boolean).join(" · ")}</p>
      {ev.changes.length > 0 && (
        <ul className="m-0 mt-1 flex list-none flex-col gap-0.5 p-0 text-xs text-encre-douce">
          {ev.changes.map((c, i) => (
            <li key={i}>
              <span className="text-texte-discret">{c.field} :</span> <del className="decoration-encre/40">{c.before}</del> <span aria-hidden="true">→ </span>
              <span className="sr-only">devient </span>
              <ins className="font-bold text-encre no-underline">{c.after}</ins>
            </li>
          ))}
        </ul>
      )}
      {ev.reason && (
        <p className="m-0 mt-1 text-xs text-encre-douce">
          <span className="text-texte-discret">Motif :</span> {ev.reason}
        </p>
      )}
      {ev.documents.map((d, i) =>
        d.url ? (
          <a key={i} href={d.url} target="_blank" rel="noopener" className={`${linkClass} inline-flex min-h-11 items-center text-xs`}>
            {d.name}
          </a>
        ) : (
          <span key={i} className="text-xs text-encre-douce">
            {d.name}
          </span>
        ),
      )}
    </article>
  );
}
