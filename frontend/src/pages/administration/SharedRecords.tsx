import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import { searchProjects, euros, readRetainedFilters, retainFilters, type RememberedList, refusalMessage, refusalOf, type Columns, type JournalEvent, type ClosedFiscalYear, type RowReceipt, type RecordList } from "../../api/administration";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { EditableCell, type Editor, type Value } from "./EditableCell";
import { SearchedChoice } from "./SearchSelect";
import { AccountLogo, accountNames } from "./AccountLogo";

// Ce que les écrans de pièces d'Administratif (Dépenses, Recettes) partagent :
// l'adresse de l'écran (filtres et tiroir dans les paramètres), les onglets de
// statut, les filtres de la v1, la liste vide, la colonne Pièce, l'édition des
// cellules et le retour du focus quand une rangée quitte la liste, et dans le
// tiroir : Fermer, les mouvements rapprochés, le journal et la suppression.

// Comment un écran nomme ses pièces (les deux sont au féminin).
export type Screen = {
  // L'adresse de l'écran dans l'application (« /administration/expenses »).
  base: string;
  // « dépense », « dépenses », « Dépense ».
  singulier: string;
  plural: string;
  Name: string;
  // L'indice du champ de recherche.
  recherche: string;
  // La liste vide d'un hub qui n'a encore aucune pièce.
  vide: string;
  // « mouvement » : « le », « supprimé ».
  masculin?: boolean;
  // Le côté des ventilations, pour le filtre « Projet ventilé ».
  allocated?: "depenses" | "recettes";
  // La liste dont les filtres sont retenus d'une visite à l'autre (comme la v1).
  memory?: RememberedList;
};

// Ce que l'écran attend d'une liste : ses rangées et ses colonnes.
type RowList<L> = { lignes: L[]; colonnes: Columns };

export const link = `font-bold text-prune underline ${focus}`;

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
export const day = (iso: string | null) =>
  iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(toDate(iso)) : null;
// Un montant en cents, tel qu'on le retape (« 1234,5 »), pour les champs du filtre.

// L'adresse de l'écran, les paramètres changés (null ou vide : retiré).
export function withIt(base: string, params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [itemKey, value] of Object.entries(changements)) {
    if (value === null || value === "") p.delete(itemKey);
    else p.set(itemKey, value);
  }
  const q = p.toString();
  return `${base}${q ? `?${q}` : ""}`;
}

// Le retour d'une pièce créée depuis un mouvement : le Rapprochement avec ses filtres
// (`retour=` en paramètre). Borné à un chemin du Rapprochement, jamais une adresse
// externe : tout autre valeur retombe sur le Rapprochement nu.
export const RECONCILIATION = "/administration/reconciliation";
export function reconciliationBack(params: URLSearchParams): string {
  const raw = params.get("return_to") ?? "";
  const ok = raw === RECONCILIATION || raw.startsWith(`${RECONCILIATION}?`);
  if (!ok || raw.includes("//") || raw.includes("\\")) return RECONCILIATION;
  return raw;
}

// Les filtres que la v1 retient (hors structure et exercice) et le marqueur d'une
// liste VOLONTAIREMENT sans filtre : sans lui, l'adresse nue remettrait les
// filtres retenus (v1 `Administratio::FiltresMemorises`).
export const RETAINED_KEYS = ["q", "quarter", "pole_id", "project_id", "receipt", "amount_min", "amount_max", "status"] as const;
const MARKER = "filters";

const filterGate = (p: URLSearchParams) => RETAINED_KEYS.some((c) => p.get(c)) || p.has(MARKER);

// Comme `avec`, pour une liste à mémoire : un lien qui ne porte plus aucun
// filtre le dit (`filtres=aucun`), pour qu'il ne soit pas pris pour un retour.
export function withFilters(screen: Screen, params: URLSearchParams, changements: Record<string, string | null>) {
  const base = withIt(screen.base, params, changements);
  if (!screen.memory) return base;
  const p = new URLSearchParams(base.split("?")[1] ?? "");
  // Dès qu'un filtre est présent, le marqueur n'a plus de raison d'être.
  if (RETAINED_KEYS.some((c) => p.get(c))) return withIt(screen.base, p, { [MARKER]: null });
  return withIt(screen.base, p, { [MARKER]: "aucun" });
}

// La mémoire des filtres, côté React. Une adresse qui porte des filtres (ou le
// marqueur) les retient ; une adresse nue (la barre, un retour) les rétablit
// avant de lire la liste. Rend vrai quand la liste peut être lue.
export function useRememberedFilters(list: RememberedList, active: boolean): boolean {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const { pathname, key } = useLocation();
  const bare = !filterGate(params);
  const last = useRef<string | null>(null);
  // Chaque arrivée sur une adresse nue relit la mémoire (la clé de navigation
  // est dans la clé de requête) : une lecture gardée d'une visite précédente
  // rétablirait des filtres périmés.
  const reading = useQuery({
    queryKey: ["administratif", "filtres", list, key],
    queryFn: ({ signal }) => readRetainedFilters(list, signal),
    enabled: active && bare,
    staleTime: 0,
    gcTime: 0,
    retry: false,
  });
  const retained = reading.data;
  const something = retained !== undefined && Object.keys(retained).length > 0;
  // Ce qu'on rétablit : les clés connues, non vides, sans le trimestre quand
  // l'adresse porte un exercice (un autre exercice n'a pas le même trimestre,
  // comme la v1).
  const fiscalYear = params.get("fiscal_year");
  const set: Record<string, string> = {};
  if (retained)
    for (const [itemKey, value] of Object.entries(retained)) {
      if (!(RETAINED_KEYS as readonly string[]).includes(itemKey) || !value) continue;
      if (itemKey === "quarter" && fiscalYear) continue;
      set[itemKey] = value;
    }
  const toRestore = bare && reading.isSuccess && Object.keys(set).length > 0;
  // Quelque chose était retenu mais rien ne se rétablit : la mémoire est vidée.
  const toForget = bare && reading.isSuccess && something && !toRestore;

  useEffect(() => {
    if (!toRestore) return;
    const p = new URLSearchParams(params);
    for (const [itemKey, value] of Object.entries(set)) p.set(itemKey, value);
    // L'adresse rétablie porte l'ensemble réduit : le PUT ci-dessous le retient.
    navigate(`${pathname}?${p.toString()}`, { replace: true });
  }, [toRestore, key]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!toForget) return;
    last.current = "{}";
    retainFilters(list, {}).catch(() => undefined);
  }, [toForget, key]); // eslint-disable-line react-hooks/exhaustive-deps

  const read = JSON.stringify(Object.fromEntries(RETAINED_KEYS.filter((c) => params.get(c)).map((c) => [c, params.get(c)])));
  useEffect(() => {
    if (!active || bare || last.current === read) return;
    last.current = read;
    retainFilters(list, JSON.parse(read) as Record<string, string>).catch(() => undefined);
  }, [active, bare, read, list]);

  if (!active) return false;
  if (!bare) return true;
  // Adresse nue : on attend la mémoire ; une erreur de lecture ne bloque pas la liste.
  return (reading.isSuccess && !toRestore) || reading.isError;
}

// La rangée voisine (la suivante, sinon la précédente) d'une pièce qui quitte la liste.
export function neighbourRecord(rows: { id: number }[], id: number): number | null {
  const i = rows.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (rows[i + 1] ?? rows[i - 1])?.id ?? null;
}

// Le lien d'ouverture d'une rangée, sinon le titre de l'écran.
export function rowLink(id: number | null): HTMLElement | null {
  const link = id === null ? null : document.querySelector<HTMLElement>(`tr[data-cle="${id}"] [data-opens-drawer]`);
  return link ?? document.querySelector<HTMLElement>("main h1");
}

// ── L'édition du tableau ─────────────────────────────────────────────────────

export type Cells<L, O> = {
  edition: { id: number; champ: string } | null;
  options: O | null;
  ouvrir: (id: number, field: string) => void;
  fermer: () => void;
  enregistrer: (d: L, field: string, column: string, value: Value) => Promise<unknown>;
};

// L'état d'un tableau de pièces : la cellule ouverte, l'annonce, l'écriture
// d'une cellule (la rangée à jour tout de suite, les totaux relus derrière),
// et le focus quand une pièce quitte la liste (sortie du filtre par une
// cellule, ou supprimée depuis le tiroir) : à sa voisine, sinon au titre.
export function useRecordTable<L extends { id: number; name?: string | null }>({
  screen,
  liste: list,
  cle: itemKey,
  recordKey,
  saveField,
  nom: name = (l) => l.name ?? null,
}: {
  screen: Screen;
  liste: RowList<L> | undefined;
  // Le nom d'une rangée dans les annonces (le libellé, le tiers…).
  nom?: (l: L) => string | null;
  // La clé des listes (« depenses ») et de la fiche (« depense ») dans le cache.
  cle: string;
  recordKey: string;
  saveField: (id: number, field: string, value: Value) => Promise<L>;
}) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const [announcement, setAnnouncement] = useState("");
  const [editing, setEditing] = useState<{ id: number; champ: string } | null>(null);
  // Les listes des cellules éditables (statuts, taux, contacts…) : chargées à
  // la première ouverture d'une cellule, puis gardées.
  const [lists, setLists] = useState(false);
  // Une pièce sortie du filtre par une cellule : le focus va à sa voisine une
  // fois la liste redessinée sans elle (pas avant : sa rangée, encore là,
  // emporterait le focus en disparaissant).
  const [output, setOutput] = useState<{ id: number; cible: number | null } | null>(null);
  useEffect(() => {
    if (!output || document.querySelector(`tr[data-cle="${output.id}"]`)) return;
    rowLink(output.cible)?.focus();
    setOutput(null);
  }, [output, list]);
  // Après une suppression, le focus va à la rangée voisine (lu par le tiroir
  // à sa fermeture) ; undefined : l'ouvreur, comme d'habitude.
  const backAfter = useRef<number | null | undefined>(undefined);
  const listKey = ["administratif", itemKey];

  // « J » et « K » passent à la pièce suivante et à la précédente quand le
  // tiroir en montre une (comme en v1) ; jamais pendant une saisie ni avec un
  // modificateur. Le focus reste là où il est : le tiroir change de pièce.
  const open = Number(params.get("record")) || null;
  const rows = list?.lignes;
  useEffect(() => {
    if (!open || !rows || params.get("mode")) return;
    const key = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.repeat || e.metaKey || e.ctrlKey || e.altKey || (e.key !== "j" && e.key !== "k")) return;
      const target = e.target as HTMLElement | null;
      // Jamais pendant une saisie, ni dans un formulaire (la confirmation d'une
      // suppression en est un : changer de pièce l'abandonnerait).
      if (target?.isContentEditable || target?.closest("input, textarea, select, form, [contenteditable=''], [contenteditable=true], [role=combobox]")) return;
      const i = rows.findIndex((r) => r.id === open);
      const neighbour = rows[i + (e.key === "j" ? 1 : -1)];
      if (i < 0 || !neighbour) return;
      e.preventDefault();
      navigate(withIt(screen.base, params, { record: String(neighbour.id), mode: null, duplicate: null }), { replace: true });
    };
    document.addEventListener("keydown", key);
    return () => document.removeEventListener("keydown", key);
  }, [open, rows, params, navigate, screen.base]);

  // Le choix de colonnes suit tout de suite, sans relire la liste.
  const setColumns = (c: Columns) => client.setQueriesData<RowList<L>>({ queryKey: listKey }, (d) => (d ? { ...d, colonnes: c } : d));
  const closeDrawer = () => navigate(withIt(screen.base, params, { record: null, mode: null, duplicate: null, from: null }), { replace: true });

  const cell: Omit<Cells<L, never>, "options"> = {
    edition: editing,
    ouvrir: (id, field) => {
      setLists(true);
      setAnnouncement("");
      setEditing({ id, champ: field });
    },
    fermer: () => setEditing(null),
    enregistrer: (d, field, column, value) => {
      const before = list?.lignes ?? [];
      return saveField(d.id, field, value).then((row) => {
        client.setQueriesData<RowList<L>>({ queryKey: listKey }, (x) => (x ? { ...x, lignes: x.lignes.map((r) => (r.id === row.id ? row : r)) } : x));
        client.invalidateQueries({ queryKey: ["administratif", recordKey, d.id] });
        const text = `Modification enregistrée (${column.toLowerCase()}) pour « ${name(row) ?? "Sans libellé"} ».`;
        // Les totaux et les onglets se relisent. Une pièce qui ne correspond
        // plus au filtre quitte la liste : le focus passe à la rangée voisine,
        // sinon au titre, et l'écran le dit.
        return client.invalidateQueries({ queryKey: listKey }).then(() => {
          const remainder = client.getQueriesData<RowList<L>>({ queryKey: listKey, type: "active" }).some(([, x]) => x?.lignes.some((r) => r.id === row.id));
          if (remainder) return setAnnouncement(text);
          setAnnouncement(`${text} ${screen.masculin ? "Il" : "Elle"} ne correspond plus au filtre et quitte la liste.`);
          setOutput({ id: row.id, cible: neighbourRecord(before, row.id) });
        });
      });
    },
  };

  // La pièce supprimée quitte la liste tout de suite ; le tiroir se ferme et
  // rend le focus à sa voisine.
  const deleted = (id: number) => {
    backAfter.current = neighbourRecord(list?.lignes ?? [], id);
    client.setQueriesData<RowList<L>>({ queryKey: listKey }, (x) => (x ? { ...x, lignes: x.lignes.filter((r) => r.id !== id) } : x));
    closeDrawer();
  };
  const back = () => {
    const target = backAfter.current;
    if (target === undefined) return null;
    backAfter.current = undefined;
    return rowLink(target);
  };

  return { annonce: announcement, setAnnouncement, listes: lists, cellule: cell, setColumns, closeDrawer, deleted, retour: back };
}

// Fabrique les cellules éditables d'un tableau : le champ de la liste blanche
// v1, l'éditeur, et la raison quand la cellule est figée (plusieurs taux,
// plusieurs projets), dite en texte.
export function editableFields<L extends { id: number; cloture?: ClosedFiscalYear | null }>(labels: Record<string, string>, cell: Omit<Cells<L, unknown>, "options">) {
  const label = (c: string) => labels[c] ?? c;
  return (
    column: string,
    field: string,
    display: (d: L) => ReactNode,
    value: (d: L) => Value,
    editor: Editor | null,
    {
      figee: frozen,
      trigger,
      libelle: labelOf,
    }: {
      figee?: (d: L) => string | null;
      trigger?: "crayon";
      // Le libellé de la valeur, pour un éditeur « recherche » (le nom du client).
      libelle?: (d: L) => string | null;
    } = {},
  ) =>
    (d: L) => {
      // Une pièce d'un exercice clôturé : seuls les champs libres se modifient
      // (v1 `_cellule_editable` : `FISCAL_FREE_ATTRIBUTES`, infobulle « Exercice X clôturé »).
      const free = field === "pole_ids" ? "pole_id" : field;
      const reason = (d.cloture && !d.cloture.libres.includes(free) ? `Exercice ${d.cloture.exercice} clôturé : ce champ est figé` : null) ?? frozen?.(d);
      if (reason)
        return (
          <span className="min-w-0 truncate" title={reason}>
            {display(d)}
            <span className="sr-only"> ({reason})</span>
          </span>
        );
      return (
        <EditableCell
          colonne={label(column)}
          display={display(d)}
          valeur={value(d)}
          editor={editor}
          trigger={trigger}
          valueLabel={labelOf?.(d) ?? null}
          ouvert={cell.edition?.id === d.id && cell.edition.champ === field}
          onOpen={() => cell.ouvrir(d.id, field)}
          onClose={cell.fermer}
          onSave={(v) => cell.enregistrer(d, field, label(column), v)}
        />
      );
    };
}

// Le libellé d'une rangée, un lien qui ouvre son tiroir.
export function OpeningLabel({ to, nom: name }: { to: string; nom: string | null }) {
  return (
    <Link
      to={to}
      className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-prune ${focus}`}
    >
      {name ?? "Sans libellé"}
    </Link>
  );
}

// Le bouton de rangée « Ouvrir le détail » (la cible du focus quand une
// rangée voisine quitte la liste).
export function OpenDetail({ to, nom: name }: { to: string; nom: string | null }) {
  return (
    <Link
      to={to}
      data-opens-drawer=""
      title="Ouvrir le détail"
      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
    >
      <PanelIcon />
      <span className="sr-only">Ouvrir le détail de « {name ?? "Sans libellé"} »</span>
    </Link>
  );
}

// ── Onglets, filtres, liste vide ─────────────────────────────────────────────

export function Tabs({ screen, liste: list }: { screen: Screen; liste: Pick<RecordList<unknown>, "onglets"> & { filtres: { status: string | null } } }) {
  const [params] = useSearchParams();
  return (
    <nav aria-label={`Statut des ${screen.plural}`} className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {list.onglets.map((o) => {
          const current = (o.cle ?? null) === (list.filtres.status ?? null);
          return (
            <li key={o.cle ?? "tous"} className="flex-none">
              <Link
                to={withFilters(screen, params, { status: o.cle, record: null })}
                aria-current={current ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  current ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle}{" "}
                <span className={`text-xs tabular-nums ${current ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// « Réinitialiser les filtres » (des filtres ou de la liste vide) disparaît
// avec les filtres : le focus va alors au champ de recherche, à défaut au titre
// de la page. Les filtres, toujours là, s'en chargent une fois la liste relue.
const reinitialisation = { demandee: false };

const WITHOUT_FILTERS = { q: null, quarter: null, pole_id: null, project_id: null, amount_min: null, amount_max: null, receipt: null };

// Les filtres s'appliquent au bouton « Filtrer » (rien ne part en changeant
// une liste ; le projet se cherche) ; « Sans justificatif » est une bascule, un lien.
export function Filters({ screen, liste: list }: { screen: Screen; liste: RecordList<unknown> }) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const id = useId();
  const f = list.filtres;
  const location = useLocation();
  // Le formulaire se lit dans l'adresse, jamais dans la réponse affichée :
  // celle-ci peut être la précédente (le temps que la nouvelle arrive), et une
  // réinitialisation y retrouverait les anciens filtres. Seul le libellé du
  // projet vient de la réponse, s'il est bien celui de l'adresse.
  const initial = () => ({
    q: params.get("q") ?? "",
    quarter: params.get("quarter") ?? "",
    pole_id: params.get("pole_id") ?? "",
    project_id: params.get("project_id") ?? "",
    projet: params.get("project_id") && params.get("project_id") === f.projet?.cle ? f.projet.libelle : null,
    amount_min: params.get("amount_min") ?? "",
    amount_max: params.get("amount_max") ?? "",
  });
  const [v, setV] = useState(initial);
  const search = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!reinitialisation.demandee || f.actifs) return;
    reinitialisation.demandee = false;
    (search.current ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [f.actifs]);
  // L'adresse change (onglet, réinitialisation, retour) : le formulaire la suit.
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps

  const send = (e: FormEvent) => {
    e.preventDefault();
    const { projet: _label, ...filters } = v; // eslint-disable-line @typescript-eslint/no-unused-vars
    navigate(withFilters(screen, params, { ...filters, record: null }));
  };
  const field = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
  const caption = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
  const reset = withFilters(screen, params, { ...WITHOUT_FILTERS, record: null });

  return (
    <form role="search" aria-label={`Filtrer les ${screen.plural}`} onSubmit={send} className={`${cardClass} grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-[2fr_1fr_1fr_1fr]`}>
      <label className={caption}>
        Recherche
        <input ref={search} type="search" name="q" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder={screen.recherche} className={field} />
      </label>
      <label className={caption}>
        Période
        <select value={v.quarter} onChange={(e) => setV({ ...v, quarter: e.target.value })} className={field}>
          <option value="">Tous les trimestres</option>
          {f.options.trimestres.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      <label className={caption}>
        Pôle
        <select value={v.pole_id} onChange={(e) => setV({ ...v, pole_id: e.target.value })} className={field}>
          <option value="">Tous les pôles</option>
          {f.options.poles.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      {f.options.projets_ventiles ? (
        <label className={caption}>
          Projet ventilé
          <SearchedChoice
            valeur={v.project_id}
            libelle={v.projet}
            search={(q, signal) => searchProjects(q, signal, screen.allocated)}
            vide="Tous les projets"
            etiquette="Projet ventilé"
            onChoose={(itemKey, label) => setV({ ...v, project_id: itemKey, projet: label })}
            testId="filtre-projet"
          />
        </label>
      ) : (
        <span className="hidden xl:block" />
      )}
      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0 sm:col-span-2 xl:col-span-1">
        <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Montant TTC, en euros</legend>
        <div className="flex items-center gap-2">
          <label htmlFor={`${id}-min`} className="sr-only">
            Au moins
          </label>
          <input
            id={`${id}-min`}
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="Au moins"
            value={v.amount_min}
            onChange={(e) => setV({ ...v, amount_min: e.target.value })}
            className={field}
          />
          <span aria-hidden="true" className="text-texte-discret">
            à
          </span>
          <label htmlFor={`${id}-max`} className="sr-only">
            Au plus
          </label>
          <input
            id={`${id}-max`}
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="Au plus"
            value={v.amount_max}
            onChange={(e) => setV({ ...v, amount_max: e.target.value })}
            className={field}
          />
        </div>
      </fieldset>
      <div className="flex flex-wrap items-end gap-2 sm:col-span-2 xl:col-span-3">
        <button type="submit" className={`${buttonClass} bg-encre text-white`}>
          Filtrer
        </button>
        <Link
          to={withFilters(screen, params, { receipt: f.justificatif ? null : "manquant", record: null })}
          aria-current={f.justificatif ? "true" : undefined}
          className={`${buttonClass} border ${f.justificatif ? "border-alerte/40 bg-tuile-rose text-ton-erreur" : "border-encre/10 bg-white text-encre"}`}
        >
          Sans justificatif{" "}
          <span className="ml-2 text-xs tabular-nums">{f.sans_justificatif}</span>
        </Link>
        {f.actifs && (
          <Link to={reset} onClick={() => (reinitialisation.demandee = true)} className={`inline-flex min-h-11 items-center px-2 text-sm ${link}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
    </form>
  );
}

export function EmptyState({ screen, liste: list }: { screen: Screen; liste: RecordList<unknown> }) {
  const [params] = useSearchParams();
  const f = list.filtres;
  const status = list.onglets.find((o) => o.cle && o.cle === f.status);
  const no = `Aucune ${screen.singulier}`;
  const message = list.aucune
    ? null
    : f.actifs
      ? `${no} ne correspond à ces filtres.`
      : status
        ? `${no} « ${status.libelle} ».`
        : list.contexte.structure
          ? `${no} pour ${list.contexte.structure.nom}.`
          : `${no} ne correspond à ces filtres.`;
  return (
    <div className={`${cardClass} p-6`} data-testid="liste-vide">
      {message ? (
        <>
          <p className="m-0 text-encre-douce">{message}</p>
          {f.actifs && (
            <Link to={withFilters(screen, params, WITHOUT_FILTERS)} onClick={() => (reinitialisation.demandee = true)} className={`mt-2 inline-flex min-h-11 items-center ${link}`}>
              Réinitialiser les filtres
            </Link>
          )}
        </>
      ) : (
        <>
          <h2 className="m-0 text-xl font-black text-encre">{no}</h2>
          <p className="mb-0 mt-2 text-encre-douce">{screen.vide}</p>
        </>
      )}
    </div>
  );
}

// ── La colonne Pièce ─────────────────────────────────────────────────────────

// Le justificatif : joint (le premier s'ouvre), manquant, interne ou pas encore
// dû ; et les mouvements rapprochés, par le logo de leur compte (Stripe,
// banque, caisse ; v1 `reconcile_cell`), qui ouvre la fiche. Tout se lit en
// texte : le nom des comptes est dans le lien, l'infobulle le répète.
export function Receipt({ ligne: row, recordLink }: { ligne: RowReceipt; recordLink: string }) {
  const p = row.piece;
  const n = row.rapprochements;
  const sources = accountNames(row.comptes);
  const reconciled = n === 1 ? `Rapprochée d'un mouvement${sources ? ` ${sources}` : ""}` : `Rapprochée de ${n} mouvements${sources ? ` (${sources})` : ""}`;
  return (
    <span className="flex items-center gap-2 text-xs">
      {p.etat === "present" && p.url ? (
        <a href={p.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center font-bold text-ton-succes underline ${focus}`}>
          {p.nombre > 1 ? `${p.nombre} justificatifs` : "Justificatif"}
          <span className="sr-only"> (nouvel onglet)</span>
        </a>
      ) : p.etat === "manquant" ? (
        <span className="rounded-md bg-tuile-rose px-1.5 font-bold text-ton-erreur">Manquant</span>
      ) : p.etat === "interne" ? (
        <span className="rounded-md bg-fond-vide px-1.5 font-bold text-encre-douce">
          Interne
          {p.titre && <span className="sr-only"> ({p.titre})</span>}
        </span>
      ) : (
        <span className="text-texte-discret">Pas encore dû</span>
      )}
      {n > 0 &&
        (row.comptes.length > 0 ? (
          <Link to={recordLink} title={reconciled} data-testid="rapprochement" className={`inline-flex min-h-11 items-center gap-0.5 rounded-md px-1 hover:bg-survol-liste ${focus}`}>
            <span className="flex items-center -space-x-1">
              {row.comptes.map((c) => (
                <AccountLogo key={c.id} compte={c} className="h-4 w-4 rounded ring-2 ring-white" />
              ))}
            </span>
            {n > 1 && (
              <span aria-hidden="true" className="font-bold tabular-nums text-encre-douce">
                ×{n}
              </span>
            )}
            <span className="sr-only">{reconciled}</span>
          </Link>
        ) : (
          <span className="text-texte-discret">{n === 1 ? "· rapprochée" : `· ${n} mouvements`}</span>
        ))}
    </span>
  );
}

export function PanelIcon() {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <rect x="3" y="3" width="18" height="18" rx="2" />
      <path d="M15 3v18" />
    </svg>
  );
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

export type Go = (changements: Record<string, string | null>) => void;

export function Close({ onClose }: { onClose: () => void }) {
  return (
    <button type="button" onClick={onClose} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

// Le tiroir pendant le chargement de la fiche, ou quand elle ne se charge pas.
export function RecordLoading({ titleId, titre: title, erreur: error, onClose }: { titleId: string; titre: string; erreur: string | null; onClose: () => void }) {
  return (
    <div className="flex flex-col gap-3 p-6">
      <div className="flex justify-end">
        <Close onClose={onClose} />
      </div>
      <h2 id={titleId} className="m-0 text-lg font-black text-encre">
        {title}
      </h2>
      {error ? (
        <p role="alert" className="m-0">
          {error}
        </p>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

// Revenu du formulaire (enregistré ou annulé), le focus n'a plus de place :
// il va au titre de la fiche.
export function useRecordTitle() {
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    const active = document.activeElement;
    const dlg = title.current?.closest("dialog");
    // Le dialogue lui-même ne compte pas comme une place : le focus y tombe
    // quand le bouton qui le portait disparaît.
    if (!active || active === document.body || active === dlg || !dlg?.contains(active)) title.current?.focus();
  }, []);
  return title;
}

// Les justificatifs joints à la pièce ; sans justificatif, s'il est requis,
// l'écran le dit en rouge. `apres` : ce qui suit la liste (l'origine interne).
export function Receipts({ fiche: record, apres: after }: { fiche: { justificatifs: { id: number; nom: string; url: string; type?: string }[]; justificatif_requis: boolean }; apres?: ReactNode }) {
  return (
    <section>
      <h3 className="m-0 mb-2 text-sm font-black text-encre">Justificatif</h3>
      {record.justificatifs.length ? (
        <>
          <ul className="m-0 flex list-none flex-col gap-1 p-0">
            {record.justificatifs.map((j) => (
              <li key={j.id}>
                <a href={j.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-sm ${link}`}>
                  {j.nom}
                  <span className="sr-only"> (nouvel onglet)</span>
                </a>
              </li>
            ))}
          </ul>
          <Viewer pieces={record.justificatifs} />
        </>
      ) : (
        !after && (
          <p className={`m-0 text-sm ${record.justificatif_requis ? "font-bold text-ton-erreur" : "text-encre-douce"}`}>
            {record.justificatif_requis ? "Justificatif manquant." : "Aucun justificatif."}
          </p>
        )
      )}
      {after}
    </section>
  );
}

// La pièce jointe en grand dans la fiche (v1 `_document_viewer`) : l'image en
// entier, le PDF dans le lecteur du navigateur, un autre type sans aperçu (le
// lien « nouvel onglet » reste au-dessus). À partir de deux pièces, des boutons
// passent de l'une à l'autre.
function Viewer({ pieces: records }: { pieces: { id: number; nom: string; url: string; type?: string }[] }) {
  const [current, setCurrent] = useState(0);
  const p = records[Math.min(current, records.length - 1)]!;
  const image = p.type?.startsWith("image/");
  return (
    <div className="mt-2 flex flex-col overflow-hidden rounded-lg border border-encre/7 bg-fond-vide" data-testid="visionneuse">
      {records.length > 1 && (
        <div role="group" aria-label="Pièces jointes" className="flex flex-wrap gap-1.5 border-b border-encre/7 bg-white px-3 py-2">
          {records.map((q, i) => (
            <button
              key={q.id}
              type="button"
              aria-pressed={i === current}
              aria-label={`Pièce ${i + 1} : ${q.nom}`}
              onClick={() => setCurrent(i)}
              className={`inline-flex min-h-11 max-w-[12rem] items-center truncate rounded-full border px-3 text-xs font-medium ${focus} ${
                i === current ? "border-prune bg-encre text-white" : "border-encre/10 bg-white text-encre-douce"
              }`}
            >
              Pièce {i + 1}
            </button>
          ))}
        </div>
      )}
      {image ? (
        <div className="flex max-h-[55dvh] items-center justify-center p-3">
          <img src={p.url} alt={p.nom} className="max-h-[50dvh] max-w-full object-contain" />
        </div>
      ) : p.type === "application/pdf" ? (
        <iframe src={p.url} title={p.nom} loading="lazy" className="h-[55dvh] w-full border-0" />
      ) : (
        <p className="m-0 px-4 py-6 text-center text-sm text-texte-discret">Pas d'aperçu pour ce type de fichier : ouvre-le dans un nouvel onglet.</p>
      )}
    </div>
  );
}

type RecordPanel = {
  mouvements: { id: number; date: string | null; compte: string | null; libelle: string | null; montant_cents: number; url: string }[];
  soldee: boolean;
  comptes: RowReceipt["comptes"];
};

// Les mouvements bancaires qui soldent la pièce (v1 `_document_transactions`).
export function Transactions({ fiche: record }: { fiche: RecordPanel }) {
  return (
    <section>
      <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
        <h3 className="m-0 flex items-center gap-2 text-sm font-black text-encre">
          Mouvements rapprochés
          {record.comptes.length > 0 && (
            <span className="flex items-center gap-1" aria-hidden="true">
              {record.comptes.map((c) => (
                <AccountLogo key={c.id} compte={c} />
              ))}
            </span>
          )}
        </h3>
        {record.mouvements.length > 0 && (
          <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${record.soldee ? "bg-tuile-pousse text-ton-succes" : "bg-tuile-ble text-ton-attention"}`}>
            {record.soldee ? "Soldée" : "Partiellement rapprochée"}
          </span>
        )}
      </div>
      {record.mouvements.length ? (
        <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0">
          {record.mouvements.map((m) => (
            <li key={m.id}>
              <AppLink url={m.url} className={`flex min-h-11 items-center justify-between gap-3 px-3 py-2 text-sm no-underline hover:bg-survol-liste ${focus}`}>
                <span className="min-w-0">
                  <span className="block text-xs font-bold text-encre-douce">{[day(m.date), m.compte].filter(Boolean).join(" · ")}</span>
                  {m.libelle && <span className="block truncate text-encre">{m.libelle}</span>}
                </span>
                <span className="flex-none font-bold tabular-nums">{euros(m.montant_cents)}</span>
              </AppLink>
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-sm text-encre-douce">Aucun mouvement rapproché.</p>
      )}
    </section>
  );
}

// Le journal de la pièce (v1 `administratio/_piece_journal`) : chaque geste,
// qui, quand, par quel chemin, ce qui a changé, le motif et les justificatifs.
export function Journal({ journal }: { journal: JournalEvent[] }) {
  const when = (iso: string) =>
    new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
  return (
    <section data-testid="journal">
      <h3 className="m-0 text-sm font-black text-encre">Journal de la pièce</h3>
      <p className="m-0 mt-0.5 text-xs text-texte-discret">Chaque modification est gardée, avec son auteur.</p>
      {journal.length ? (
        <ol className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
          {journal.map((e) => (
            <li key={e.id} className="rounded-xl border border-encre/7 px-3 py-2 text-sm">
              <p className="m-0 flex flex-wrap items-baseline justify-between gap-x-3">
                <strong className="text-encre">{e.libelle}</strong>
                <span className="text-xs tabular-nums text-texte-discret">
                  {when(e.quand)} · {e.qui} · {e.source}
                </span>
              </p>
              {e.changements.length > 0 && (
                <ul className="m-0 mt-1 flex list-none flex-col gap-0.5 p-0 text-xs text-encre-douce">
                  {e.changements.map((c, i) => (
                    <li key={i} className="break-words">
                      {c.champ} : <span className="line-through decoration-encre/40">{c.avant}</span>
                      <span className="sr-only"> devient </span>
                      <span aria-hidden="true"> → </span>
                      <strong className="font-bold text-encre">{c.apres}</strong>
                    </li>
                  ))}
                </ul>
              )}
              {e.motif && <p className="m-0 mt-1 text-xs text-encre-douce">Motif : {e.motif}</p>}
              {e.documents.map((doc, i) =>
                doc.url ? (
                  <a key={i} href={doc.url} target="_blank" rel="noopener" className={`mt-1 inline-flex min-h-11 items-center text-xs ${link}`}>
                    {doc.nom}
                    <span className="sr-only"> (nouvel onglet)</span>
                  </a>
                ) : (
                  <p key={i} className="m-0 mt-1 text-xs text-encre-douce">
                    {doc.nom}
                  </p>
                ),
              )}
            </li>
          ))}
        </ol>
      ) : (
        <p className="m-0 mt-2 text-xs text-texte-discret">Rien au journal pour l'instant.</p>
      )}
    </section>
  );
}

// Pourquoi une pièce ne se supprime pas, comme la fiche v1.
const REFUSAL: Record<string, string> = {
  rapprochee: "Cette pièce est rapprochée d'un mouvement : défais d'abord le rapprochement, puis supprime-la.",
  exercice_cloture: "Cette pièce est dans un exercice clôturé : elle ne se supprime plus.",
  facturee: "Cette recette porte une facture de vente : une facture ne s'efface jamais, corrige-la par une note de crédit.",
};

// Supprimer, comme la fiche v1 : un motif pour une pièce numérotée ; refusé
// pour une pièce rapprochée, facturée ou d'un exercice clôturé, et l'écran
// dit pourquoi.
export function Deletion({
  screen,
  fiche: record,
  supprimer: remove,
  announce,
  onDeleted,
  refus: refusal = REFUSAL,
  explanation = "La pièce quitte les comptes ; ses justificatifs restent lisibles depuis le journal.",
  reasonLabel = "Motif de la suppression (la pièce est numérotée)",
}: {
  screen: Screen;
  // Pourquoi elle ne se supprime pas, par code de refus.
  refus?: Record<string, string>;
  explanation?: string;
  reasonLabel?: string;
  fiche: { id: number; libelle: string | null; suppression: { possible: boolean; motif_requis: boolean; refus: string | null } };
  supprimer: (id: number, reason: string) => Promise<unknown>;
  announce: (text: string) => void;
  onDeleted: () => void;
}) {
  const client = useQueryClient();
  const [open, setOpen] = useState(false);
  const [reason, setReason] = useState("");
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const id = useId();
  const button = useRef<HTMLButtonElement>(null);
  const reasonField = useRef<HTMLTextAreaElement>(null);
  const confirm = useRef<HTMLButtonElement>(null);
  const s = record.suppression;

  // Le bouton « Supprimer la … » laisse sa place au formulaire : le focus va
  // au motif, ou, sans motif à donner, à « Supprimer définitivement ».
  useEffect(() => {
    if (open) (reasonField.current ?? confirm.current)?.focus();
  }, [open]);

  if (!s.possible)
    return (
      <section>
        <h3 className="m-0 text-sm font-black text-encre">Supprimer</h3>
        <p className="m-0 mt-1 text-sm text-encre-douce">{refusal[s.refus ?? ""] ?? REFUSAL.exercice_cloture}</p>
      </section>
    );

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    if (s.motif_requis && !reason.trim()) {
      setError("Indique le motif : le journal des pièces le garde avec la pièce.");
      reasonField.current?.focus();
      return;
    }
    setSending(true);
    setError(null);
    remove(record.id, reason.trim()).then(
      () => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        announce(`${screen.Name} « ${record.libelle ?? "Sans libellé"} » ${screen.masculin ? "supprimé" : "supprimée"}.`);
        onDeleted();
      },
      (err) => {
        setSending(false);
        setError(refusalMessage(refusalOf(err), "La suppression n'a pas abouti. Réessaie."));
      },
    );
  };

  return (
    <section>
      <h3 className="m-0 text-sm font-black text-encre">Supprimer</h3>
      {!open ? (
        <button
          ref={button}
          type="button"
          onClick={() => setOpen(true)}
          className={`mt-2 inline-flex min-h-11 items-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte ${focus}`}
        >
          Supprimer {screen.masculin ? "le" : "la"} {screen.singulier}
        </button>
      ) : (
        <form onSubmit={send} noValidate className="mt-2 flex flex-col gap-2 rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <p className="m-0 text-sm text-encre">{explanation}</p>
          {s.motif_requis && (
            <label className="flex flex-col gap-1 text-xs font-bold text-encre-douce">
              {reasonLabel}
              <textarea
                ref={reasonField}
                value={reason}
                onChange={(e) => setReason(e.target.value)}
                rows={2}
                aria-invalid={error ? true : undefined}
                aria-describedby={error ? `${id}-erreur` : undefined}
                className={`rounded-xl border border-filet-champ bg-white px-3 py-2 text-[15px] font-normal text-encre ${focus}`}
              />
            </label>
          )}
          {error && (
            <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button ref={confirm} type="submit" aria-disabled={sending || undefined} className={`inline-flex min-h-11 items-center rounded-full border-2 border-alerte bg-white px-4 text-sm font-bold text-alerte aria-disabled:opacity-50 ${focus}`}>
              {sending ? "Suppression…" : "Supprimer définitivement"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                setError(null);
                requestAnimationFrame(() => button.current?.focus());
              }}
              className={`inline-flex min-h-11 items-center rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`}
            >
              Annuler
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

export { SearchedChoice, type Searcher } from "./SearchSelect";
