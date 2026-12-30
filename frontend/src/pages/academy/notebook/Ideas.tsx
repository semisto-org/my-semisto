import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../../api/client";
import { usePromoteIdea, useIdeas, useDeleteIdea, type Idea, type Ideas as IdeaData } from "../../../api/academyIdeas";
import { SearchableList } from "../../../ui/SearchableList";
import { button as buttonClass, createButton as createButtonClass, AcademyFrame, AppLink, card as cardClass, focus, useLens } from "../AcademyLayout";
import { Dialog } from "./Dialog";

// Academy › Idées, d'après l'écran v1 `/academio/ideas` : le carnet des
// activités à monter un jour. Recherche dans le titre, les notes, la
// catégorie et les tags (les mots trouvés sont surlignés), filtres par
// catégorie et par tag. Sur chaque idée : « En faire une activité » (la
// modale qui confirme et laisse corriger le nom), « Supprimer » (après
// confirmation). Noter une idée et la modifier (éditeur riche) ouvrent `IdeaPage`.
export function Ideas() {
  const lens = useLens();
  const [params] = useSearchParams();
  const query = useIdeas(params, lens === true);

  return (
    <AcademyFrame
      rubrique="Idées"
      onglet="ideas"
      lentille={lens}
      query={query}
      actions={(d) => (
        <AppLink url={d.actions.nouvelle} className={createButtonClass} data-testid="nouvelle-idee">
          <span aria-hidden="true">+</span>Nouvelle idée
        </AppLink>
      )}
    >
      {(d) => <Notebook d={d} chargement={query.isPlaceholderData} />}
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

function Notebook({ d, chargement: loading }: { d: IdeaData; chargement: boolean }) {
  const [, setParams] = useSearchParams();
  const f = d.filtres;
  const filter = Boolean(f.q || f.categorie || f.tag);
  const bar = useRef<HTMLDivElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const status = useRef<HTMLParagraphElement>(null);
  // Après une suppression : on attend le carnet relu pour y placer le focus.
  const [after, setAfter] = useState<{ neighbourRecord: number | null; avant: IdeaData } | null>(null);
  useEffect(() => {
    if (!after || d === after.avant) return;
    const target = after.neighbourRecord === null ? null : document.querySelector<HTMLElement>(`[data-idea="${after.neighbourRecord}"] h2`);
    (target ?? status.current)?.focus();
    setAfter(null);
  }, [after, d]);

  const set = (key: string, value: string) =>
    setParams(
      (before) => {
        const p = new URLSearchParams(before);
        if (value) p.set(key, value);
        else p.delete(key);
        return p;
      },
      { replace: key === "q" },
    );

  return (
    <>
      {d.total > 0 && (
        <div ref={bar} role="search" aria-label="Filtres" className="flex flex-wrap items-center gap-2">
          <Search onSearch={(q) => set("q", q)} />
          {f.categories.length > 0 && (
            <SearchableList
              etiquette="Filtrer par catégorie"
              testId="idees-categorie"
              className="w-full sm:w-60"
              valeur={f.categorie ?? ""}
              options={[{ valeur: "", libelle: "Toutes les catégories" }, ...f.categories.map((c) => ({ valeur: c, libelle: c }))]}
              onChoose={(v) => set("category", v)}
            />
          )}
          {f.tags.length > 0 && (
            <SearchableList
              etiquette="Filtrer par tag"
              testId="idees-tag"
              className="w-full sm:w-60"
              valeur={f.tag ?? ""}
              options={[{ valeur: "", libelle: "Tous les tags" }, ...f.tags.map((t) => ({ valeur: t, libelle: `#${t}` }))]}
              onChoose={(v) => set("tag", v)}
            />
          )}
          {filter && (
            <button
              type="button"
              onClick={() => {
                setParams(new URLSearchParams());
                bar.current?.querySelector<HTMLInputElement>("input[type=search]")?.focus();
              }}
              className={`inline-flex min-h-11 items-center px-2 text-sm text-encre-douce underline underline-offset-2 hover:text-encre ${focus}`}
            >
              Réinitialiser
            </button>
          )}
        </div>
      )}

      {/* Vides, les deux régions restent dans l'arbre d'accessibilité (sr-only, pas hidden) : leur premier message est annoncé. */}
      <p role="status" aria-busy={loading} className="m-0 text-sm text-texte-discret empty:sr-only" data-testid="idees-compte">
        {filter ? account(d.idees.length, d.total) : ""}
      </p>
      <p ref={status} tabIndex={-1} role="status" className="m-0 text-sm font-semibold text-ton-succes focus:outline-none empty:sr-only" data-testid="idees-annonce">
        {announcement}
      </p>

      {d.idees.length > 0 ? (
        <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2 lg:grid-cols-3" data-testid="idees">
          {d.idees.map((idea, i) => (
            <Card
              key={idea.id}
              idee={idea}
              mots={d.mots}
              activite={d.actions.activite}
              onDeleted={() => {
                setAnnouncement("Idée supprimée.");
                // Le focus va à l'idée suivante (sinon la précédente, sinon l'annonce).
                setAfter({ neighbourRecord: (d.idees[i + 1] ?? d.idees[i - 1])?.id ?? null, avant: d });
              }}
            />
          ))}
        </ul>
      ) : filter ? (
        <div className={`${cardClass} p-6`} data-testid="idees-aucune">
          <h2 className="m-0 text-lg font-black text-encre">Aucune idée trouvée</h2>
          <p className="mb-0 mt-2 text-encre-douce">Rien ne correspond à cette recherche. Essaie un autre mot, ou réinitialise les filtres.</p>
        </div>
      ) : (
        <div className={`${cardClass} p-6`} data-testid="idees-vide">
          <h2 className="m-0 text-lg font-black text-encre">Aucune idée pour l'instant</h2>
          <p className="mb-4 mt-2 text-encre-douce">Les formations, visites et activités qu'on aimerait monter un jour, avant qu'elles ne se perdent.</p>
          <AppLink url={d.actions.nouvelle} className={createButtonClass}>
            <span aria-hidden="true">+</span>Nouvelle idée
          </AppLink>
        </div>
      )}
    </>
  );
}

const account = (n: number, total: number) => (n === 0 ? `Aucune idée sur ${total}` : `${n} ${n > 1 ? "idées" : "idée"} sur ${total}`);

// La recherche, lancée en tapant ; le champ suit l'adresse (?q=).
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
      aria-label="Chercher dans le carnet"
      placeholder="Chercher dans le carnet…"
      autoComplete="off"
      data-testid="idees-q"
      onChange={(e) => {
        const q = e.target.value;
        setText(q);
        window.clearTimeout(timer.current);
        timer.current = window.setTimeout(() => onSearch(q.trim()), 300);
      }}
      className="min-h-11 w-full min-w-0 rounded-full border border-encre/20 bg-white px-4 text-[15px] text-encre placeholder:text-texte-discret focus:outline-2 focus:outline-prune sm:max-w-xs"
    />
  );
}

function Card({ idee: idea, mots: words, activite: activity, onDeleted }: { idee: Idea; mots: string[]; activite: string; onDeleted: () => void }) {
  const [open, setOpen] = useState<"promouvoir" | "supprimer" | null>(null);
  const promoteBtn = useRef<HTMLButtonElement>(null);
  const deleteBtn = useRef<HTMLButtonElement>(null);
  const close = () => {
    const back = open === "promouvoir" ? promoteBtn : deleteBtn;
    setOpen(null);
    window.setTimeout(() => back.current?.focus(), 0);
  };
  const filter = (key: string, value: string) => `?${new URLSearchParams({ [key]: value }).toString()}`;
  const bullet = `inline-flex min-h-11 items-center no-underline ${focus}`;

  return (
    <li className={`${cardClass} flex flex-col p-4`} data-testid="idee" data-idea={idea.id}>
      <div className="flex items-start justify-between gap-2">
        <h2 tabIndex={-1} className="m-0 min-w-0 break-words text-lg font-bold text-encre focus:outline-none" data-testid="idee-titre">
          {highlight(idea.titre, words)}
        </h2>
        {idea.categorie && (
          <Link to={filter("category", idea.categorie)} className={`${bullet} shrink-0`} data-testid="idee-categorie">
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-prune hover:bg-tuile-lavande">
              <span className="sr-only">Voir les idées </span>
              {idea.categorie}
            </span>
          </Link>
        )}
      </div>
      {idea.apercu && <p className="m-0 mt-1 line-clamp-4 whitespace-pre-line break-words text-sm text-encre-douce">{highlight(idea.apercu, words)}</p>}
      {idea.tags.length > 0 && (
        <ul className="m-0 mt-1 flex list-none flex-wrap gap-x-1 p-0">
          {idea.tags.map((t) => (
            <li key={t}>
              <Link to={filter("tag", t)} className={bullet} data-testid="idee-tag">
                <span className="rounded-full bg-encre/5 px-2 py-0.5 text-xs text-encre-douce hover:bg-encre/10">
                  <span className="sr-only">Voir les idées </span>#{t}
                </span>
              </Link>
            </li>
          ))}
        </ul>
      )}
      <div className="mt-auto flex flex-wrap items-center justify-between gap-x-3 border-t border-encre/5 pt-1 text-sm">
        <button
          ref={promoteBtn}
          type="button"
          aria-haspopup="dialog"
          onClick={() => setOpen("promouvoir")}
          className={`inline-flex min-h-11 items-center font-semibold text-ton-succes hover:text-ton-succes ${focus}`}
          data-testid="idee-promouvoir"
        >
          En faire une activité
        </button>
        <span className="flex items-center gap-3">
          <AppLink url={idea.modifier} className={`inline-flex min-h-11 items-center font-medium text-prune hover:underline ${focus}`}>
            Modifier<span className="sr-only"> « {idea.titre} »</span>
          </AppLink>
          <button
            ref={deleteBtn}
            type="button"
            aria-haspopup="dialog"
            onClick={() => setOpen("supprimer")}
            className={`inline-flex min-h-11 items-center text-texte-discret hover:text-alerte ${focus}`}
            data-testid="idee-supprimer"
          >
            Supprimer<span className="sr-only"> « {idea.titre} »</span>
          </button>
        </span>
      </div>
      {open === "promouvoir" && <Promote idee={idea} activite={activity} onClose={close} />}
      {open === "supprimer" && (
        <Delete
          idee={idea}
          onClose={close}
          onDeleted={() => {
            setOpen(null);
            onDeleted();
          }}
        />
      )}
    </li>
  );
}

// v1 (2026-10-05) : la promotion passe par une modale qui confirme et laisse
// corriger le nom ; l'activité créée s'ouvre ensuite sur sa page (v2), avec
// l'annonce du flash v1.
function Promote({ idee: idea, activite: activity, onClose }: { idee: Idea; activite: string; onClose: () => void }) {
  const [name, setName] = useState(idea.titre);
  const promote = usePromoteIdea();
  const navigate = useNavigate();
  const [empty, setEmpty] = useState(false);
  const field = useRef<HTMLInputElement>(null);
  const send = () => {
    if (promote.isPending) return;
    if (!name.trim()) {
      setEmpty(true);
      field.current?.focus();
      return;
    }
    promote.mutate(
      { id: idea.id, nom: name.trim() },
      {
        onSuccess: (r) =>
          navigate(activity.replace("{id}", String(r.activity_type.id)).replace(/^\/app/, ""), {
            state: { annonce: `« ${r.activity_type.name} » est entrée au catalogue. Organise sa première session quand tu veux.` },
          }),
      },
    );
  };
  return (
    <Dialog titre="En faire une activité" onClose={onClose}>
      <p className="m-0 text-sm text-encre-douce">L'idée quitte le carnet et entre au catalogue des activités. Tu pourras ensuite y organiser des sessions.</p>
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          send();
        }}
        className="flex flex-col gap-3"
      >
        <label className="flex flex-col gap-1 text-sm font-semibold text-encre">
          Nom de l'activité
          <input
            ref={field}
            value={name}
            onChange={(e) => {
              setName(e.target.value);
              setEmpty(false);
            }}
            aria-invalid={empty || undefined}
            aria-describedby={empty ? `nom-vide-${idea.id}` : undefined}
            className="min-h-11 rounded-xl border border-encre/20 px-3 text-[15px] font-normal focus:outline-2 focus:outline-prune"
            data-testid="idee-promouvoir-nom"
          />
        </label>
        {empty && (
          <p id={`nom-vide-${idea.id}`} role="alert" className="m-0 text-sm font-semibold text-encre">
            Donne un nom à l'activité.
          </p>
        )}
        {promote.isError && (
          <p role="alert" className="m-0 text-sm font-semibold text-encre">
            {error(promote.error)}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-2">
          <button type="submit" aria-disabled={promote.isPending} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`} data-testid="idee-promouvoir-confirmer">
            {promote.isPending ? "Création…" : "Créer l'activité"}
          </button>
          <button type="button" onClick={onClose} className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}>
            Annuler
          </button>
        </div>
      </form>
    </Dialog>
  );
}

function Delete({ idee: idea, onClose, onDeleted }: { idee: Idea; onClose: () => void; onDeleted: () => void }) {
  const remove = useDeleteIdea();
  return (
    <Dialog titre="Supprimer cette idée ?" onClose={onClose}>
      <p className="m-0 break-words text-sm text-encre-douce">« {idea.titre} » quitte le carnet.</p>
      {remove.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-encre">
          {error(remove.error)}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          aria-disabled={remove.isPending}
          onClick={() => {
            if (!remove.isPending) remove.mutate(idea.id, { onSuccess: onDeleted });
          }}
          className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
          data-testid="idee-supprimer-confirmer"
        >
          {remove.isPending ? "Suppression…" : "Supprimer"}
        </button>
        <button type="button" onClick={onClose} className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}>
          Annuler
        </button>
      </div>
    </Dialog>
  );
}

const error = (e: unknown) =>
  e instanceof ApiError && e.status === 404 ? "Cette idée n'est plus dans le carnet. Recharge la page." : "Ça n'a pas abouti. Réessaie.";
