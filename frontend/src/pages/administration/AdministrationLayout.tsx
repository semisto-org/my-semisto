import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { Link, useLocation } from "react-router";
import type { UseQueryResult } from "@tanstack/react-query";
import { ApiError } from "../../api/client";
import type { AdministrationHome, Bar, AdministrationContext, BarEntry } from "../../api/administration";
import { useMe } from "../../api/me";
import { Breadcrumb } from "../../ui/Navigation";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";

// La coquille d'Administratif (v1 `administratio/_barre_contenu` + `_header`) :
// la barre de la lentille, avec la structure et l'exercice en tête puis les
// cinq groupes d'écrans, et l'en-tête de l'écran (titre, sous-titre, gestes).
// Les écrans pas encore refaits s'ouvrent en v1 (rechargement complet), la
// structure et l'exercice avec. Pas de texte d'intro. Elle dit aussi l'accès
// réservé, le chargement et l'échec.

const ACCENT = "var(--color-prune)";

// Sans la lentille, ni requête ni écran (le serveur refuserait de toute façon).
export function useAdministrationLens() {
  const me = useMe();
  return me.data ? me.data.grants.includes("administratio") : null;
}

type Data = Pick<AdministrationHome, "barre" | "contexte">;

export function AdministrationFrame<T extends Data>({
  titre: title,
  subtitle,
  screen,
  lentille: lens,
  query,
  actions,
  structureRequired = false,
  notFilter = false,
  children,
}: {
  titre: string;
  subtitle?: (data: T) => string;
  screen: string;
  lentille: boolean | null;
  query: UseQueryResult<T>;
  actions?: (data: T) => ReactNode;
  // L'écran regarde toujours UNE structure (TVA, caisse) : pas de « Toutes ».
  structureRequired?: boolean;
  // L'écran ne lit ni la structure ni l'exercice (la boîte Peppol) : les choix
  // restent proposés (ils suivent la personne d'un écran à l'autre) et le disent.
  // `"exercice"` : l'écran filtre par structure mais ne lit pas l'exercice (les Membres : une
  // adhésion n'a pas de date de pièce) ; seule la barre d'exercice le dit.
  notFilter?: boolean | "exercice";
  children: (data: T) => ReactNode;
}) {
  const h1 = useRef<HTMLHeadingElement>(null);
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const data = query.data;

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6 lg:grid lg:grid-cols-[15rem_minmax(0,1fr)] lg:items-start lg:gap-10">
      {data && !refuse ? <AdministrationBar barre={data.barre} contexte={data.contexte} screen={screen} structureRequired={structureRequired} notFilter={notFilter} /> : <div className="hidden lg:block" />}

      <div className="flex min-w-0 flex-col gap-6">
        <Breadcrumb
          items={[
            { libelle: "Administratif", to: screen === "overview" ? undefined : "/administration" },
            { libelle: title },
          ]}
        />
        <header className="flex flex-wrap items-end justify-between gap-4">
          <div className="min-w-0">
            <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
              {title}
            </h1>
            {data && !refuse && subtitle && <p className="mb-0 mt-1 text-sm text-texte-discret">{subtitle(data)}</p>}
          </div>
          {data && !refuse && actions && <div data-page-actions="" className="flex flex-wrap items-center gap-2">{actions(data)}</div>}
        </header>

        {refuse ? (
          <div role="alert" className={`${cardClass} p-6`}>
            <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
            <p className="mb-0 mt-2 text-encre-douce">Administratif est réservé aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
          </div>
        ) : query.isPending ? (
          <p role="status" className="m-0 text-texte-discret">
            Chargement…
          </p>
        ) : query.isError && !data ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger cette page.</p>
            <button
              type="button"
              onClick={() => {
                void query.refetch().then(() => h1.current?.focus());
              }}
              className={`${buttonClass} bg-encre text-white`}
            >
              Réessayer
            </button>
          </div>
        ) : data ? (
          children(data)
        ) : null}
      </div>
    </div>
  );
}

// ── La barre ───────────────────────────────────────────────────────────────

function AdministrationBar({
  barre: bar,
  contexte: context,
  screen,
  structureRequired,
  notFilter,
}: {
  barre: Bar;
  contexte: AdministrationContext;
  screen: string;
  structureRequired: boolean;
  notFilter: boolean | "exercice";
}) {
  const [open, setOpen] = useState(false);
  const idNav = useId();
  const location = useLocation();
  // Changer d'écran ou de choix referme la navigation du téléphone.
  useEffect(() => setOpen(false), [location.pathname, location.search]);

  return (
    <aside className={`${cardClass} flex min-w-0 flex-col gap-3 p-3 lg:sticky lg:top-6`} aria-label="Administratif">
      <StructureChoice contexte={context} required={structureRequired} notFilter={notFilter === true} />
      <FiscalYearChoice contexte={context} notFilter={notFilter !== false} />
      <button
        type="button"
        aria-expanded={open}
        aria-controls={idNav}
        onClick={() => setOpen((o) => !o)}
        className={`flex min-h-11 items-center justify-between rounded-xl border border-encre/10 px-3 text-[15px] font-bold text-encre lg:hidden ${focus}`}
      >
        Sections d'Administratif
        <span aria-hidden="true">{open ? "▴" : "▾"}</span>
      </button>
      <nav id={idNav} aria-label="Sections d'Administratif" className={`${open ? "flex" : "hidden"} flex-col gap-1 lg:flex`}>
        <BarEntryLink entry={bar.accueil} actif={screen === bar.accueil.cle} />
        {bar.groupes.map((group) => (
          <div key={group.cle} data-testid={`groupe-${group.cle}`}>
            {/* Un libellé de groupe, pas un titre : la barre précède le titre de l'écran. */}
            <p id={`${idNav}-${group.cle}`} className="mb-1 mt-3 px-3 text-xs font-bold text-texte-discret">
              {group.libelle}
            </p>
            <ul aria-labelledby={`${idNav}-${group.cle}`} className="m-0 flex list-none flex-col gap-0.5 p-0">
              {group.entrees.map((e) => (
                <li key={e.cle}>
                  <BarEntryLink entry={e} actif={screen === e.cle} />
                </li>
              ))}
            </ul>
          </div>
        ))}
        <ul className="m-0 mt-3 flex list-none flex-col gap-0.5 border-t border-encre/10 p-0 pt-3">
          {bar.reglages.map((e) => (
            <li key={e.cle}>
              <BarEntryLink entry={e} actif={screen === e.cle} />
            </li>
          ))}
        </ul>
      </nav>
    </aside>
  );
}

function BarEntryLink({ entry, actif: active }: { entry: BarEntry; actif: boolean }) {
  return (
    <AppLink
      url={entry.url}
      aria-current={active ? "page" : undefined}
      data-testid={`entree-${entry.cle}`}
      className={`flex min-h-11 items-center gap-2 rounded-xl px-3 text-[15px] no-underline ${focus} ${
        active ? "bg-tuile-lavande font-bold text-prune" : "text-encre hover:bg-survol-liste"
      }`}
    >
      <span className="min-w-0 flex-1 truncate">{entry.libelle}</span>
      {entry.badge ? <span className="sr-only">, </span> : null}
      {entry.badge ? (
        <span className="flex-none rounded-full bg-encre px-2 text-xs font-bold leading-5 text-white">
          {entry.badge}
          <span className="sr-only"> en attente</span>
        </span>
      ) : null}
    </AppLink>
  );
}

// ── Structure et exercice : une liste de liens qu'on déplie ─────────────────
// Le choix réécrit l'adresse de l'écran ; rien ne s'enregistre en choisissant
// (l'exercice est retenu par la session, comme en v1, à la lecture suivante).

function withIt(search: string, changements: Record<string, string | null>): string {
  const params = new URLSearchParams(search);
  for (const [key, value] of Object.entries(changements)) {
    if (value === null) params.delete(key);
    else params.set(key, value);
  }
  const q = params.toString();
  return q ? `?${q}` : "";
}

function Dropdown({
  libelle: label,
  valeur: value,
  detail,
  choix: choice,
  testid,
}: {
  libelle: string;
  valeur: string;
  detail: string;
  choix: { cle: string; libelle: string; detail?: string; to: string; actif: boolean }[];
  testid: string;
}) {
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const id = useId();
  const location = useLocation();
  const close = () => {
    setOpen(false);
    trigger.current?.focus();
  };
  useEffect(() => setOpen(false), [location.search]);

  return (
    <div
      className="relative"
      data-testid={testid}
      // Le focus qui quitte la liste (Tab, clic ailleurs) la referme, sans le reprendre.
      onBlur={(e) => {
        if (open && !e.currentTarget.contains(e.relatedTarget as Node | null)) setOpen(false);
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape" && open) {
          e.stopPropagation();
          close();
        }
      }}
    >
      <button
        ref={trigger}
        type="button"
        aria-expanded={open}
        aria-controls={id}
        onClick={() => setOpen((o) => !o)}
        className={`flex min-h-11 w-full items-center gap-2 rounded-xl border border-filet-champ bg-white px-3 py-1.5 text-left ${focus}`}
      >
        <span className="flex min-w-0 flex-1 flex-col leading-tight">
          <span className="text-xs text-texte-discret">{label}</span>
          <span className="truncate text-[15px] font-bold text-encre">{value}</span>
          <span className="truncate text-xs text-texte-discret">{detail}</span>
        </span>
        <span aria-hidden="true" className="flex-none text-texte-discret">
          {open ? "▴" : "▾"}
        </span>
      </button>
      {open && (
        <ul id={id} className="m-0 mt-1 flex max-h-80 list-none flex-col gap-0.5 overflow-y-auto rounded-xl border border-encre/10 bg-white p-1">
          {choice.map((c) => (
            <li key={c.cle}>
              <Link
                to={c.to}
                aria-current={c.actif ? "true" : undefined}
                onClick={() => {
                  // Le bouton reprend le focus : la liste qui se ferme ne le perd pas.
                  setOpen(false);
                  requestAnimationFrame(() => trigger.current?.focus());
                }}
                className={`flex min-h-11 items-center gap-2 rounded-lg px-3 text-[15px] text-encre no-underline hover:bg-survol-liste ${focus} ${c.actif ? "font-bold" : ""}`}
              >
                <span className="min-w-0 flex-1 truncate">{c.libelle}</span>
                {c.detail && <span className="flex-none text-xs text-texte-discret">{c.detail}</span>}
                {c.actif && (
                  <span aria-hidden="true" className="flex-none" style={{ color: ACCENT }}>
                    ✓
                  </span>
                )}
              </Link>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

const NOT_FILTER = "Non filtré ici";

function StructureChoice({ contexte: context, required, notFilter }: { contexte: AdministrationContext; required: boolean; notFilter: boolean }) {
  const { search, pathname } = useLocation();
  const { structures, structure } = context;
  const shown = structure ?? (structures.length === 1 ? structures[0]! : null);
  const name = shown?.nom ?? "Toutes les structures";
  if (structures.length < 2) {
    return (
      <p className="m-0 flex min-h-11 flex-col justify-center rounded-xl px-3 leading-tight" data-testid="structure">
        <span className="text-xs text-texte-discret">Structure</span>
        <span className="truncate text-[15px] font-bold text-encre">{name}</span>
        {notFilter && <span className="truncate text-xs text-texte-discret">{NOT_FILTER}</span>}
      </p>
    );
  }
  const choice = [
    ...(required ? [] : [{ cle: "toutes", libelle: "Toutes les structures", to: pathname + withIt(search, { structure_id: null }), actif: !structure }]),
    ...structures.map((s) => ({ cle: String(s.id), libelle: s.nom, to: pathname + withIt(search, { structure_id: String(s.id) }), actif: structure?.id === s.id })),
  ];
  const detail = notFilter ? NOT_FILTER : required ? "Déclarante" : structure ? "Filtre de cet écran" : `${structures.length} structures`;
  return <Dropdown libelle="Structure" valeur={name} detail={detail} choix={choice} testid="structure" />;
}

const WITHOUT_PERIOD = { period: null, quarter: null, record: null };

function FiscalYearChoice({ contexte: context, notFilter }: { contexte: AdministrationContext; notFilter: boolean }) {
  const { search, pathname } = useLocation();
  const { exercice: fiscalYear, exercices: fiscalYears } = context;
  const year = new Date().getFullYear();
  const status = (a: number) => (fiscalYears.find((e) => e.annee === a)?.cloture ? "Clôturé" : a === year ? "En cours" : "Ouvert");
  const value = fiscalYear ? `Exercice ${fiscalYear}` : "Tous les exercices";
  const detail = notFilter ? NOT_FILTER : fiscalYear ? status(fiscalYear) : "Aucun filtre de date";
  // Changer d'exercice retire les filtres de période et la pièce ouverte, comme
  // en v1 (`administratio_barre_vers_exercice`) : ils appartenaient à l'ancien.
  const choice = [
    ...fiscalYears.map((e) => ({
      cle: String(e.annee),
      libelle: `Exercice ${e.annee}`,
      detail: status(e.annee),
      to: pathname + withIt(search, { fiscal_year: String(e.annee), ...WITHOUT_PERIOD }),
      actif: fiscalYear === e.annee,
    })),
    { cle: "tous", libelle: "Tous les exercices", to: pathname + withIt(search, { fiscal_year: "tous", ...WITHOUT_PERIOD }), actif: fiscalYear === null },
  ];
  return <Dropdown libelle="Exercice" valeur={value} detail={detail} choix={choice} testid="exercice" />;
}
