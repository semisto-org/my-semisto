import { useEffect, useId, useRef, useState, type FormEvent, type KeyboardEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { readPositifAmount } from "../../lib/enteredAmount";
import { euros, type Columns } from "../../api/administration";
import {
  addAdjustment,
  correctRecord,
  registerUpload,
  noteUploadPayment,
  vatQuery,
  removeUpload,
  removeAdjustment,
  useVat,
  type Choice,
  type Grid,
  type RecordItem,
  type ExpenseRecord,
  type RevenueRecord,
  type Vat as VatData,
} from "../../api/administrationVat";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";
import { Empty } from "../../ui/Empty";

// v2 (A14) : la TVA du trimestre d'Administratif (v1 `administratio/tva#show`).
// Le trimestre de la structure déclarante : la synthèse, la complétude, les
// pièces du trimestre corrigées en ligne (le tableau d'Administratif, chaque
// cellule qui pèse sur la déclaration), les grilles et les régularisations
// 61 et 62, la ventilation par taux et le dépôt. Les montants viennent tous de
// l'API (`VatReturn`, au cent de la v1) : l'écran n'en calcule aucun, sauf les
// totaux du pied du tableau. Le fichier Intervat est un fichier rendu par Rails ;
// l'inscription du dépôt, le paiement, son retrait et les régularisations se font
// dans la page (API `vat-declarations`, `vat-adjustments`). La page v1
// `administratio/tva#show` mène ici (`RedirectionReact`).

const linkClass = `font-bold text-prune underline ${focus}`;
const sectionTitleClass = "m-0 text-lg font-black text-encre";

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const day = (iso: string | null | undefined) =>
  iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(toDate(iso)) : null;
const longDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(toDate(iso));

function withIt(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [key, value] of Object.entries(changements)) {
    if (value === null || value === "") p.delete(key);
    else p.set(key, value);
  }
  const q = p.toString();
  return `/administration/vat${q ? `?${q}` : ""}`;
}

const recordKey = (p: RecordItem) => `${p.sorte === "depense" ? "depense" : "recette"}-${p.id}`;

// ── La correction d'un champ, partagée par les cellules et le tiroir ────────

type Error = { cle: string; champ: string; piece: string; message: string };

type Context = {
  options: VatData["options"];
  enregistrer: (record: RecordItem, field: string, value: string | string[]) => Promise<boolean>;
  erreur: Error | null;
};

const FIELD_LABELS: Record<string, string> = {
  invoice_date: "Date",
  date: "Date",
  vat_number: "N° TVA",
  vat_rate: "Taux TVA",
  billing_zone: "Zone",
  supply_nature: "Nature",
  eu_vat_rate: "Autoliquidation",
  expense_type: "Type",
  category: "Catégorie",
  pole_ids: "Pôles",
  pole_id: "Pôle",
  legal_rubric: "Rubrique",
  status: "Statut",
};
const fieldLabel = (record: RecordItem, field: string) =>
  field === "contrepartie" ? (record.sorte === "depense" ? "Fournisseur" : "Client") : (FIELD_LABELS[field] ?? field);

export function Vat() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = useVat(params, lens === true);
  const path = vatQuery(params);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<Error | null>(null);
  // Les pièces que la dernière correction a rendues : une pièce corrigée qui
  // quitte le filtre « À corriger » reste ouverte dans le tiroir.
  const [retained, setRetained] = useState<Record<string, RecordItem>>({});
  const open = params.get("record");

  const save = async (record: RecordItem, field: string, value: string | string[]) => {
    setAnnouncement("Enregistrement…");
    setError(null);
    try {
      const r = await correctRecord(path, record, field, value);
      client.setQueryData<VatData>(["administratif", "tva", path], (d) => (d ? { ...d, ...r.tva } : d));
      setRetained((m) => ({ ...m, [recordKey(r.piece)]: r.piece }));
      void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
      void client.invalidateQueries({ queryKey: ["administratif", "depenses"] });
      setAnnouncement(r.message);
      return true;
    } catch (e) {
      const body = e instanceof ApiError ? (e.details.error as { message?: string } | undefined) : undefined;
      const message = body?.message ?? "La correction n'a pas pu être enregistrée. Réessaie.";
      setError({ cle: `${recordKey(record)}-${field}`, champ: fieldLabel(record, field), piece: record.libelle || "Sans libellé", message });
      setAnnouncement("");
      return false;
    }
  };

  return (
    <AdministrationFrame
      titre="TVA"
      screen="tva"
      lentille={lens}
      query={query}
      structureRequired
      subtitle={(t) => {
        const structure = t.filtres.structures.find((s) => s.id === t.filtres.structure_id);
        return [t.filtres.trimestre.libelle, structure?.nom, `à déposer au plus tard le ${day(t.filtres.trimestre.echeance)}`].filter(Boolean).join(" · ");
      }}
    >
      {(t) => {
        const ctx: Context = { options: t.options, enregistrer: save, erreur: error };
        const record = open ? (t.pieces.lignes.find((p) => recordKey(p) === open) ?? retained[open] ?? null) : null;
        return (
          <div className="flex min-w-0 flex-col gap-8" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {query.isPlaceholderData ? "Mise à jour de la page…" : announcement}
            </p>
            <Quarters tva={t} />
            {t.verrou && (
              <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre" data-testid="verrou">
                <strong>Exercice {t.verrou.exercice} clôturé.</strong> {t.verrou.message}
              </p>
            )}
            {t.franchise && (
              <div className="rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre" data-testid="franchise">
                <p className="m-0 font-bold">{t.franchise.titre}</p>
                <p className="m-0 mt-1 text-encre-douce">{t.franchise.aide}</p>
              </div>
            )}
            <Summary tva={t} />
            <Completeness tva={t} />
            <Records tva={t} ctx={ctx} />
            {t.grilles && <Grids tva={t} />}
            <Allocation tva={t} />
            {t.depot && <Upload tva={t} />}
            <nav aria-label="Listes du trimestre" className="flex flex-wrap gap-2">
              <AppLink url={t.liens.depenses} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                Dépenses du trimestre
              </AppLink>
              <AppLink url={t.liens.recettes} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                Recettes du trimestre
              </AppLink>
              <AppLink url={t.liens.listing} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                Listing clients annuel
              </AppLink>
            </nav>
            {open && (
              <RecordDrawer piece={record} ctx={ctx} onClose={() => navigate(withIt(params, { record: null }), { replace: true })} />
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

// ── Les trimestres de l'exercice ─────────────────────────────────────────────

function Quarters({ tva: vat }: { tva: VatData }) {
  const [params] = useSearchParams();
  const f = vat.filtres;
  return (
    <nav aria-label="Trimestre" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {f.trimestres.map((q) => {
          const current = q.cle === f.trimestre.cle;
          return (
            <li key={q.cle} className="flex-none">
              <Link
                to={withIt(params, { quarter: q.cle, record: null })}
                aria-current={current ? "page" : undefined}
                className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-4 text-[15px] no-underline ${focus} ${
                  current ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {q.libelle}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// ── Synthèse et complétude ───────────────────────────────────────────────────

function Summary({ tva: vat }: { tva: VatData }) {
  const s = vat.synthese;
  const kpi = "flex min-w-0 flex-col gap-1 p-4";
  const label = "text-xs font-bold text-texte-discret";
  return (
    <section aria-labelledby="tva-synthese" className="flex flex-col gap-3">
      <h2 id="tva-synthese" className="sr-only">
        Synthèse du trimestre
      </h2>
      <dl className="m-0 grid gap-3 sm:grid-cols-2 xl:grid-cols-4" data-testid="synthese">
        <div className={`${cardClass} ${kpi}`}>
          <dt className={label}>Recettes HT</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(s.recettes_ht)}</dd>
          <dd className="m-0 text-xs tabular-nums text-texte-discret">{euros(s.recettes_ttc)} TTC</dd>
        </div>
        <div className={`${cardClass} ${kpi}`}>
          <dt className={label}>Dépenses HT</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(s.depenses_ht)}</dd>
          <dd className="m-0 text-xs tabular-nums text-texte-discret">{euros(s.depenses_ttc)} TTC</dd>
        </div>
        <div className={`${cardClass} ${kpi}`}>
          <dt className={label}>Résultat HT</dt>
          <dd className={`m-0 text-2xl font-black tabular-nums ${s.resultat_ht < 0 ? "text-ton-erreur" : "text-encre"}`}>{euros(s.resultat_ht)}</dd>
          <dd className="m-0 text-xs text-texte-discret">Recettes moins dépenses</dd>
        </div>
        <div className={`${kpi} rounded-[22px] border ${s.sens === "a_payer" ? "border-ton-attention/20 bg-tuile-ble" : "border-ton-succes/20 bg-tuile-pousse"}`} data-testid="solde">
          <dt className="text-xs font-bold text-encre-douce">{s.solde_libelle}</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(Math.abs(s.solde))}</dd>
          <dd className="m-0 text-xs text-encre-douce">Grilles 54 + 55 + 56 moins 59</dd>
        </div>
      </dl>
    </section>
  );
}

function Completeness({ tva: vat }: { tva: VatData }) {
  const c = vat.completude;
  return (
    <section aria-labelledby="tva-completude" className="flex flex-col gap-3">
      <h2 id="tva-completude" className={sectionTitleClass}>
        Complétude de la déclaration
      </h2>
      {c.prete ? (
        <p className="m-0 rounded-xl border border-ton-succes/20 bg-tuile-pousse px-4 py-3 text-sm font-bold text-ton-succes" data-testid="prete">
          {c.message}
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="controles">
          {c.controles.map((k) => (
            <li key={k.cle}>
              <details className={`${cardClass} group`}>
                <summary className={`flex min-h-11 cursor-pointer list-none items-center gap-3 rounded-[22px] px-4 py-2 text-[15px] font-bold text-encre ${focus}`}>
                  <span className="inline-flex h-6 min-w-6 flex-none items-center justify-center rounded-full bg-tuile-ble px-1.5 text-xs tabular-nums text-ton-attention">{k.nombre}</span>
                  <span className="min-w-0 flex-1">{k.libelle}</span>
                  <span aria-hidden="true" className="flex-none text-texte-discret transition group-open:rotate-90">
                    ›
                  </span>
                </summary>
                <ul className="m-0 list-none divide-y divide-encre/7 border-t border-encre/7 px-4 py-1 text-sm">
                  {k.elements.map((e) => (
                    <li key={`${e.sorte}-${e.id}`} className="flex items-center justify-between gap-3">
                      <AppLink url={e.url} className={`flex min-h-11 min-w-0 flex-1 flex-col justify-center py-1 no-underline ${focus}`}>
                        <span className="truncate font-bold text-prune underline">{e.libelle}</span>
                        {e.sorte === "mouvement" && (
                          <span className="truncate text-xs text-texte-discret">{[day(e.date), e.compte, e.memo].filter(Boolean).join(" · ")}</span>
                        )}
                      </AppLink>
                      <span className="flex-none tabular-nums text-encre-douce">{euros(e.montant)}</span>
                    </li>
                  ))}
                  {k.autres > 0 && <li className="py-2 text-xs text-texte-discret">Et {k.autres} autres.</li>}
                </ul>
              </details>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// ── Les pièces du trimestre ──────────────────────────────────────────────────

function Records({ tva: vat, ctx }: { tva: VatData; ctx: Context }) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const p = vat.pieces;
  const open = params.get("record");
  const path = vatQuery(params);
  const setColumns = (c: Columns) =>
    client.setQueryData<VatData>(["administratif", "tva", path], (d) => (d ? { ...d, pieces: { ...d.pieces, colonnes: c } } : d));
  const totals = p.lignes.reduce((t, l) => ({ ht: t.ht + l.ht, tva: t.tva + l.tva, ttc: t.ttc + l.ttc }), { ht: 0, tva: 0, ttc: 0 });
  const tab = p.onglets.find((o) => o.cle === p.onglet);

  return (
    <section aria-labelledby="tva-pieces" className="flex min-w-0 flex-col gap-3" data-testid="pieces">
      <h2 id="tva-pieces" tabIndex={-1} className={`${sectionTitleClass} focus:outline-none`}>
        Pièces du trimestre
      </h2>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <nav aria-label="Sorte de pièces" className="-mx-1 overflow-x-auto px-1">
          <ul className="m-0 flex list-none gap-1 p-0">
            {p.onglets.map((o) => {
              const current = o.cle === p.onglet;
              return (
                <li key={o.cle} className="flex-none">
                  <Link
                    to={withIt(params, { tab: o.cle === "depenses" ? null : o.cle, record: null })}
                    aria-current={current ? "page" : undefined}
                    className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                      current ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                    }`}
                  >
                    {o.libelle}
                    <span className={`text-xs tabular-nums ${current ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>
                    {o.a_corriger > 0 && (
                      <span className={`rounded-full px-1.5 text-xs font-bold ${current ? "bg-white/20 text-white" : "bg-tuile-rose text-ton-erreur"}`}>
                        {o.a_corriger} à corriger
                      </span>
                    )}
                  </Link>
                </li>
              );
            })}
          </ul>
        </nav>
        <Link
          to={withIt(params, { to_fix: p.a_corriger ? null : "1", record: null })}
          aria-current={p.a_corriger ? "true" : undefined}
          className={`${buttonClass} border ${p.a_corriger ? "border-alerte/40 bg-tuile-rose text-ton-erreur" : "border-encre/10 bg-white text-encre"}`}
        >
          À corriger seulement
        </Link>
      </div>
      {ctx.erreur && (
        <p role="alert" className="m-0 rounded-xl border border-alerte/30 bg-tuile-rose px-4 py-3 text-sm text-ton-erreur" data-testid="erreur">
          <strong>
            {ctx.erreur.piece}, {ctx.erreur.champ} :
          </strong>{" "}
          {ctx.erreur.message}
        </p>
      )}
      {p.lignes.length === 0 ? (
        <p className={`${cardClass} m-0 p-6 text-encre-douce`} data-testid="pieces-vide">
          {p.vide}
        </p>
      ) : (
        <Table<RecordItem>
          legende={`Pièces du trimestre : ${tab?.libelle ?? ""}`}
          colonnes={p.colonnes}
          definitions={definitions(ctx, params)}
          lignes={p.lignes}
          cle={(l) => l.id}
          current={open && p.lignes.some((l) => recordKey(l) === open) ? Number(open.split("-")[1]) : null}
          labelFooter={`Total des pièces affichées (${p.lignes.length.toLocaleString("fr-BE")})`}
          onColumns={setColumns}
          onOpen={(l) => navigate(withIt(params, { record: recordKey(l) }))}
        />
      )}
      {/* Les listes que proposent les champs texte (une fois pour la page). */}
      <datalist id="tva-contacts">
        {vat.options.contacts.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      <datalist id="tva-categories-depense">
        {vat.options.categories_depense.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      <datalist id="tva-categories-recette">
        {vat.options.categories_recette.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
    </section>
  );

  function definitions(ctx: Context, params: URLSearchParams): Record<string, DefinitionColumn<RecordItem>> {
    const cell = (field: string) => (l: RecordItem) => <Cell piece={l} champ={field} ctx={ctx} />;
    return {
      repere: { render: (l) => <Landmark piece={l} /> },
      date: { render: (l) => <Cell piece={l} champ={l.sorte === "depense" ? "invoice_date" : "date"} ctx={ctx} /> },
      name: {
        render: (l) => (
          <Link
            to={withIt(params, { record: recordKey(l) })}
            data-opens-drawer=""
            className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-prune ${focus}`}
          >
            {l.libelle || "Sans libellé"}
          </Link>
        ),
      },
      contrepartie: { render: cell("contrepartie") },
      vat_number: { render: cell("vat_number") },
      vat_rate: { render: cell("vat_rate") },
      billing_zone: { render: cell("billing_zone") },
      supply_nature: { render: cell("supply_nature") },
      eu_vat_rate: { render: cell("eu_vat_rate") },
      expense_type: { render: cell("expense_type") },
      category: { render: cell("category") },
      poles: { render: cell("pole_ids") },
      legal_rubric: { render: cell("legal_rubric") },
      pole: { render: cell("pole_id") },
      status: { render: cell("status") },
      piece: { render: (l) => <Receipt piece={l} /> },
      ht: { right: true, render: (l) => euros(l.ht), total: euros(totals.ht) },
      tva: {
        right: true,
        render: (l) => (
          <span className="inline-flex flex-col items-end leading-tight">
            <span>{euros(l.tva)}</span>
            {l.sorte === "depense" && l.tva_autoliquidee !== 0 && <span className="text-xs text-texte-discret">+ {euros(l.tva_autoliquidee)} autoliq.</span>}
          </span>
        ),
        total: euros(totals.tva),
      },
      ttc: { right: true, render: (l) => <span className="font-bold text-encre">{euros(l.ttc)}</span>, total: euros(totals.ttc) },
      numero: { render: (l) => l.numero && <span className="font-mono text-xs text-encre-douce">{l.numero}</span> },
    };
  }
}

// Ce qui manque à la pièce : le premier manque en mots, et combien d'autres.
function Landmark({ piece: record }: { piece: RecordItem }) {
  const m = record.manques;
  if (m.length === 0) return <span className="text-xs font-bold text-ton-succes">Complète</span>;
  const blocked = m.some((x) => x.niveau === "bloque");
  return (
    <span className={`rounded-md px-1.5 text-xs font-bold leading-5 ${blocked ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`} data-testid="repere">
      {m[0]!.libelle}
      {m.length > 1 && ` +${m.length - 1}`}
    </span>
  );
}

// La cellule « Pièce » de la v1 : le justificatif joint, manquant, interne, ou pas encore dû.
function Receipt({ piece: record }: { piece: RecordItem }) {
  const docs = record.documents;
  if (docs.length)
    return (
      <a href={docs[0]!.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-xs font-bold text-ton-succes underline ${focus}`}>
        {docs.length > 1 ? `${docs.length} justificatifs` : "Justificatif"}
        <span className="sr-only"> (nouvel onglet)</span>
      </a>
    );
  if (record.justificatif_requis)
    return (
      <AppLink url={record.url} className={`inline-flex min-h-11 items-center ${focus}`}>
        <span className="rounded-md bg-tuile-rose px-1.5 text-xs font-bold leading-5 text-ton-erreur">Manquant</span>
        <span className="sr-only"> : ouvrir la pièce pour l'ajouter</span>
      </AppLink>
    );
  if (record.origine_interne)
    return (
      <span className="rounded-md bg-fond-vide px-1.5 text-xs font-bold leading-5 text-encre-douce" data-testid="interne">
        Interne<span className="sr-only">, {record.origine_interne_libelle}</span>
      </span>
    );
  return <span className="text-xs text-texte-discret">Pas encore dû</span>;
}

// ── Les champs : valeur, affichage, contrôle ─────────────────────────────────

type Spec = { genre: "select"; options: Choice[] } | { genre: "texte"; liste?: string; mono?: boolean } | { genre: "date" } | { genre: "poles" };

function valueOf(p: RecordItem, field: string): string {
  const d = p.sorte === "depense" ? (p as ExpenseRecord) : null;
  const r = p.sorte !== "depense" ? (p as RevenueRecord) : null;
  switch (field) {
    case "invoice_date":
    case "date":
      return p.date ?? "";
    case "contrepartie":
      return p.contrepartie ?? "";
    case "vat_number":
      return p.numero_tva ?? "";
    case "vat_rate":
      return p.taux.valeur;
    case "billing_zone":
      return d?.zone ?? "";
    case "supply_nature":
      return d?.nature ?? "";
    case "eu_vat_rate":
      return d?.autoliquidation ?? "";
    case "expense_type":
      return d?.type ?? "";
    case "category":
      return p.categorie ?? "";
    case "status":
      return p.statut;
    case "legal_rubric":
      return r?.rubrique ?? "";
    case "pole_id":
      return r?.pole ? String(r.pole.id) : "";
    default:
      return "";
  }
}

function specOf(p: RecordItem, field: string, o: VatData["options"]): Spec {
  const expense = p.sorte === "depense";
  const belgian = expense && (p as ExpenseRecord).zone === "belgium";
  switch (field) {
    case "invoice_date":
    case "date":
      return { genre: "date" };
    case "contrepartie":
      return { genre: "texte", liste: "tva-contacts" };
    case "vat_number":
      return { genre: "texte", mono: true };
    case "category":
      return { genre: "texte", liste: expense ? "tva-categories-depense" : "tva-categories-recette" };
    case "vat_rate":
      return { genre: "select", options: expense ? o.taux_depense : o.taux_recette };
    case "billing_zone":
      return { genre: "select", options: o.zones };
    case "supply_nature":
      return { genre: "select", options: o.natures };
    case "eu_vat_rate":
      return { genre: "select", options: belgian ? o.autoliquidation_belgique : o.autoliquidation };
    case "expense_type":
      return { genre: "select", options: o.types };
    case "status":
      return { genre: "select", options: expense ? o.statuts_depense : o.statuts_recette };
    case "legal_rubric":
      return { genre: "select", options: [{ valeur: "", libelle: "Aucune" }, ...o.rubriques] };
    case "pole_id":
      return { genre: "select", options: [{ valeur: "", libelle: "Sans pôle" }, ...o.poles.map((x) => ({ valeur: String(x.id), libelle: x.libelle }))] };
    default:
      return { genre: "poles" };
  }
}

const empty = <Empty />;
const toCorrect = (text: string) => <span className="rounded-md bg-tuile-rose px-1.5 text-xs font-bold leading-5 text-ton-erreur">{text}</span>;

function display(p: RecordItem, field: string): ReactNode {
  const missing = p.manques.some((m) => m.champs.includes(field));
  const d = p.sorte === "depense" ? (p as ExpenseRecord) : null;
  const r = p.sorte !== "depense" ? (p as RevenueRecord) : null;
  switch (field) {
    case "invoice_date":
    case "date":
      return p.date ? <span className="tabular-nums">{day(p.date)}</span> : missing ? toCorrect("Sans date") : empty;
    case "contrepartie":
      return p.contrepartie ?? empty;
    case "vat_number":
      return p.numero_tva ? <span className="font-mono text-xs">{p.numero_tva}</span> : missing ? toCorrect("À ajouter") : empty;
    case "vat_rate":
      return <span className="text-xs tabular-nums">{p.taux.libelle}</span>;
    case "billing_zone":
      return <span className="text-xs">{d?.zone_libelle}</span>;
    case "supply_nature":
      if (d?.zone === "belgium") return <Empty label="sans objet" />;
      return d ? <span className="text-xs">{d.nature_libelle ?? "À choisir"}</span> : empty;
    case "eu_vat_rate":
      if (d?.autoliquidation) return <span className="text-xs tabular-nums">{d.autoliquidation} %</span>;
      return d?.zone === "belgium" ? <span className="text-xs text-texte-discret">Aucune</span> : toCorrect("À vérifier");
    case "expense_type":
      return <span className="text-xs">{d?.type_libelle}</span>;
    case "category":
      return p.categorie ? <span className="text-xs">{p.categorie}</span> : empty;
    case "status":
      return <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">{p.statut_libelle}</span>;
    case "legal_rubric":
      return r?.rubrique_libelle ? <span className="text-xs">{r.rubrique_libelle}</span> : empty;
    case "pole_id":
      return r?.pole ? <span className="text-xs">{r.pole.libelle}</span> : empty;
    case "pole_ids":
      return d?.poles.length ? (
        <span className="flex gap-1">
          {d.poles.map((x) => (
            <span key={x.id} className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">
              {x.libelle}
            </span>
          ))}
        </span>
      ) : (
        empty
      );
    default:
      return empty;
  }
}

// Une cellule du tableau : au repos, sa valeur (un bouton si elle se corrige) ;
// activée, le contrôle à sa place. Entrée ou la sortie enregistrent (les
// flèches d'une liste ne font que la parcourir), Échap annule ; le focus revient à la cellule. Les pôles se choisissent dans
// le tiroir (plusieurs cases), comme les champs qu'une rangée ne montre pas.
function Cell({ piece: record, champ: field, ctx }: { piece: RecordItem; champ: string; ctx: Context }) {
  const [editing, setEditing] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const render = useRef(false);
  const errId = useId();
  const content = display(record, field);
  const editable = record.champs.includes(field);
  const inError = ctx.erreur?.cle === `${recordKey(record)}-${field}`;

  useEffect(() => {
    if (editing || !render.current) return;
    render.current = false;
    // La pièce corrigée peut quitter le filtre : le focus va au titre de la section.
    requestAnimationFrame(() => (trigger.current?.isConnected ? trigger.current : document.getElementById("tva-pieces"))?.focus());
  }, [editing]);

  if (field === "vat_rate" && record.taux.multi)
    return (
      <AppLink url={`${record.url}&mode=edit`} className={`inline-flex min-h-11 items-center gap-1 text-xs text-encre underline ${focus}`}>
        {record.taux.libelle}
        <span className="rounded-md bg-tuile-lavande px-1.5 font-bold text-prune">Plusieurs taux</span>
      </AppLink>
    );
  if (!editable || field === "pole_ids")
    return (
      <span className="inline-flex items-center gap-1">
        {content}
        {!editable && record.verrouillee && (
          <span className="sr-only">, exercice clôturé</span>
        )}
      </span>
    );
  if (editing)
    return (
      <Check
        piece={record}
        champ={field}
        ctx={ctx}
        compact
        onFinished={(keyboard) => {
          // Fini au clavier (Entrée, Échap) : le focus revient à la cellule.
          // Fini en sortant du champ (Tab, clic ailleurs) : il reste où la personne l'a mis.
          render.current = keyboard;
          setEditing(false);
        }}
      />
    );
  return (
    <button
      ref={trigger}
      type="button"
      onClick={() => setEditing(true)}
      aria-describedby={inError ? errId : undefined}
      data-field={field}
      className={`inline-flex min-h-11 min-w-11 max-w-full items-center gap-1 rounded-md px-1 text-left hover:bg-survol-liste ${inError ? "ring-2 ring-alerte" : ""} ${focus}`}
    >
      {content}
      <span className="sr-only">
        , {fieldLabel(record, field)} de « {record.libelle || "Sans libellé"} », modifier
      </span>
      {inError && (
        <span id={errId} className="sr-only">
          {ctx.erreur?.message}
        </span>
      )}
    </button>
  );
}

// Le contrôle d'un champ. `compact` : dans la cellule (libellé pour les seuls
// lecteurs d'écran, `onFini(clavier)` à la fin : vrai si elle vient d'Entrée ou
// d'Échap) ; sinon dans le tiroir, libellé visible.
function Check({
  piece: record,
  champ: field,
  ctx,
  compact = false,
  onFinished,
}: {
  piece: RecordItem;
  champ: string;
  ctx: Context;
  compact?: boolean;
  onFinished?: (keyboard: boolean) => void;
}) {
  const spec = specOf(record, field, ctx.options);
  const initial = valueOf(record, field);
  const [v, setV] = useState(initial);
  const sending = useRef(false);
  const ref = useRef<HTMLInputElement & HTMLSelectElement>(null);
  // La pièce corrigée revient du serveur : le champ suit sa nouvelle valeur.
  useEffect(() => setV(initial), [initial]);
  useEffect(() => {
    if (compact) ref.current?.focus();
  }, [compact]);

  // Annulé par Échap : la sortie qui suit (le contrôle retiré) n'envoie rien.
  const cancelled = useRef(false);
  const send = async (value: string, keyboard = false) => {
    if (sending.current || cancelled.current) return;
    if (value === initial) return onFinished?.(keyboard);
    sending.current = true;
    await ctx.enregistrer(record, field, value);
    sending.current = false;
    onFinished?.(keyboard);
  };
  const cancel = () => {
    cancelled.current = true;
    setV(initial);
    onFinished?.(true);
  };
  const classe = `min-h-11 w-full min-w-28 rounded-lg border border-encre/20 bg-white px-2 text-sm text-encre ${focus} ${spec.genre === "texte" && spec.mono ? "font-mono" : ""}`;
  const labelText = fieldLabel(record, field);
  const label = compact ? (
    <span className="sr-only">
      {labelText} de « {record.libelle || "Sans libellé"} »
    </span>
  ) : (
    <span className="text-xs font-bold text-texte-discret">{labelText}</span>
  );
  const keyboard = (e: KeyboardEvent) => {
    if (e.key === "Escape" && compact) {
      e.preventDefault();
      e.stopPropagation();
      cancel();
    }
  };

  if (spec.genre === "select")
    return (
      <label className="flex min-w-0 flex-col gap-1">
        {label}
        <select
          ref={ref}
          value={v}
          // Les flèches parcourent la liste sans rien envoyer : le choix part à
          // Entrée ou à la sortie du champ (Échap annule, dans la cellule).
          onChange={(e) => setV(e.target.value)}
          onBlur={() => void send(v)}
          onKeyDown={(e) => {
            keyboard(e);
            if (e.key === "Enter") {
              e.preventDefault();
              void send(v, true);
            }
          }}
          className={classe}
        >
          {spec.options.map((o) => (
            <option key={o.valeur} value={o.valeur}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
    );
  if (spec.genre === "poles") return null;
  return (
    <label className="flex min-w-0 flex-col gap-1">
      {label}
      <input
        ref={ref}
        type={spec.genre === "date" ? "date" : "text"}
        list={spec.genre === "texte" ? spec.liste : undefined}
        autoComplete="off"
        spellCheck={false}
        value={v}
        onChange={(e) => setV(e.target.value)}
        onKeyDown={(e) => {
          keyboard(e);
          if (e.key === "Enter") {
            e.preventDefault();
            void send(v, true);
          }
        }}
        onBlur={() => void send(v)}
        className={classe}
      />
    </label>
  );
}

// ── Le tiroir d'une pièce ────────────────────────────────────────────────────

function RecordDrawer({ piece: record, ctx, onClose }: { piece: RecordItem | null; ctx: Context; onClose: () => void }) {
  const titleId = useId();
  const close = (
    <button type="button" onClick={onClose} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
  if (!record)
    return (
      <SideDrawer titleId={titleId} onClose={onClose}>
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">{close}</div>
          <h2 id={titleId} className="m-0 text-lg font-black text-encre">
            Pièce introuvable
          </h2>
          <p className="m-0 text-encre-douce">Cette pièce n'est pas dans les pièces de ce trimestre.</p>
        </div>
      </SideDrawer>
    );
  const d = record.sorte === "depense" ? (record as ExpenseRecord) : null;
  const order =
    record.sorte === "depense"
      ? ["invoice_date", "contrepartie", "vat_number", "vat_rate", "billing_zone", "supply_nature", "eu_vat_rate", "expense_type", "category", "status"]
      : ["date", "contrepartie", "vat_number", "vat_rate", "legal_rubric", "category", "pole_id", "status"];
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <article className="flex flex-col" data-testid="tiroir-piece">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
            {record.numero && <span className="font-mono">{record.numero}</span>}
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 font-bold">{record.statut_libelle}</span>
            <span className="ml-auto">{close}</span>
          </div>
          <h2 id={titleId} className="m-0 mt-1 text-lg font-black text-encre">
            {record.libelle || "Sans libellé"}
          </h2>
          <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(record.ttc)}</p>
          <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">
            HT {euros(record.ht)} · TVA {euros(record.tva)}
            {d && d.tva_autoliquidee !== 0 && ` · autoliquidée ${euros(d.tva_autoliquidee)}`}
          </p>
          <AppLink url={record.url} className={`mt-2 inline-flex min-h-11 items-center text-sm ${linkClass}`}>
            Ouvrir la pièce
          </AppLink>
        </header>
        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          {record.verrouillee && (
            <p className="m-0 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre">Exercice clôturé : seuls le statut, les pôles et le n° TVA se corrigent encore.</p>
          )}
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">À corriger</h3>
            {record.manques.length ? (
              <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="manques">
                {record.manques.map((m) => (
                  <li key={m.cle} className={`rounded-xl px-3 py-2 text-sm ${m.niveau === "bloque" ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`}>
                    <strong>{m.libelle}.</strong> {m.aide}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="m-0 text-sm text-ton-succes">Rien ne manque.</p>
            )}
          </section>
          <section className="grid gap-4 sm:grid-cols-2" aria-label="Champs de la déclaration">
            {order.map((field) =>
              record.champs.includes(field) && !(field === "vat_rate" && record.taux.multi) ? (
                <Check key={field} piece={record} champ={field} ctx={ctx} />
              ) : (field === "supply_nature" && d?.zone === "belgium") ? null : (
                <div key={field} className="flex flex-col gap-1">
                  <span className="text-xs font-bold text-texte-discret">{fieldLabel(record, field)}</span>
                  <span className="flex min-h-11 items-center text-sm">{display(record, field)}</span>
                </div>
              ),
            )}
          </section>
          {d && <Poles piece={d} ctx={ctx} />}
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">Justificatif</h3>
            {record.documents.length ? (
              <ul className="m-0 flex list-none flex-col gap-1 p-0">
                {record.documents.map((j) => (
                  <li key={j.id}>
                    <a href={j.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-sm ${linkClass}`}>
                      {j.nom}
                      <span className="sr-only"> (nouvel onglet)</span>
                    </a>
                  </li>
                ))}
              </ul>
            ) : (
              <p className={`m-0 text-sm ${record.justificatif_requis ? "font-bold text-ton-erreur" : "text-encre-douce"}`}>
                {record.justificatif_requis ? "Justificatif manquant." : (record.origine_interne_libelle ?? "Aucun justificatif.")}
              </p>
            )}
          </section>
        </div>
      </article>
    </SideDrawer>
  );
}

function Poles({ piece: record, ctx }: { piece: ExpenseRecord; ctx: Context }) {
  const chosen = record.poles.map((p) => String(p.id));
  const editable = record.champs.includes("pole_ids");
  return (
    <fieldset className="m-0 border-0 p-0">
      <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Pôles</legend>
      {ctx.options.poles.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Aucun pôle dans ce hub.</p>
      ) : (
        <div className="flex flex-wrap gap-x-4">
          {ctx.options.poles.map((p) => {
            const checkmark = chosen.includes(String(p.id));
            return (
              <label key={p.id} className="flex min-h-11 items-center gap-2 text-sm text-encre">
                <input
                  type="checkbox"
                  checked={checkmark}
                  aria-disabled={!editable || undefined}
                  onChange={() => {
                    if (!editable) return;
                    void ctx.enregistrer(record, "pole_ids", checkmark ? chosen.filter((c) => c !== String(p.id)) : [...chosen, String(p.id)]);
                  }}
                  className="h-5 w-5 accent-prune"
                />
                {p.libelle}
              </label>
            );
          })}
        </div>
      )}
    </fieldset>
  );
}

// ── Les grilles et les régularisations ───────────────────────────────────────

function GridTable({ legende: caption, grilles: grids, outsideField }: { legende: string; grilles: Grid[]; outsideField?: { libelle: string; montant: number } }) {
  return (
    <div className={`${cardClass} min-w-0 overflow-hidden`}>
      <table className="w-full border-collapse text-sm" data-testid={`grilles-${caption === "Sorties" ? "sorties" : "entrees"}`}>
        <caption className="border-b border-encre/10 bg-fond-vide px-4 py-2 text-left text-xs font-bold text-texte-discret">{caption}, base HT</caption>
        <tbody>
          {grids.map((g) => (
            <tr key={g.code} className={`border-b border-encre/7 last:border-0 ${g.total ? "bg-fond-vide" : ""}`} data-grid={g.code}>
              <th scope="row" className={`px-4 py-2 text-left align-top ${g.total ? "font-bold text-encre" : "font-normal text-encre-douce"}`}>
                <span className="font-mono text-xs text-texte-discret">[{g.code}]</span> {g.libelle}
              </th>
              <td className="whitespace-nowrap px-4 py-2 text-right align-top font-bold tabular-nums text-encre">{euros(g.montant)}</td>
            </tr>
          ))}
          {outsideField && (
            <tr>
              <th scope="row" className="px-4 py-2 text-left align-top text-xs font-normal text-texte-discret">
                {outsideField.libelle}
              </th>
              <td className="whitespace-nowrap px-4 py-2 text-right align-top text-xs tabular-nums text-texte-discret">{euros(outsideField.montant)}</td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}

function Grids({ tva: vat }: { tva: VatData }) {
  const g = vat.grilles!;
  const s = vat.synthese;
  return (
    <section aria-labelledby="tva-grilles" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-grilles" className={sectionTitleClass}>
        Déclaration périodique
      </h2>
      {s.verdict && (
        <div className={`rounded-xl border px-4 py-3 text-sm ${s.sens === "a_payer" ? "border-ton-attention/20 bg-tuile-ble text-ton-attention" : "border-ton-succes/20 bg-tuile-pousse text-ton-succes"}`} data-testid="verdict">
          <p className="m-0 font-bold">{s.verdict.texte}</p>
          <p className="m-0 mt-1">{s.sens === "a_payer" ? "Solde en faveur de l'État (grille 71), à payer avec la déclaration." : "Solde en ta faveur (grille 72) : l'État te doit ce montant, en restitution ou en report."}</p>
          {s.verdict.compte && <p className="m-0 mt-2 rounded-lg bg-white/70 px-3 py-2">{s.verdict.compte}</p>}
        </div>
      )}
      <div className="grid min-w-0 gap-3 lg:grid-cols-2">
        <GridTable legende="Sorties" grilles={g.sorties} outsideField={g.hors_champ} />
        <GridTable legende="Entrées" grilles={g.entrees} />
      </div>
      <dl className="m-0 grid gap-3 sm:grid-cols-2">
        {g.soldes.map((x) => (
          <div key={x.code} className={`${cardClass} flex items-baseline justify-between gap-3 px-4 py-3`} data-grid={x.code}>
            <dt className="text-sm text-encre-douce">
              <span className="font-mono text-xs text-texte-discret">[{x.code}]</span> {x.libelle}
            </dt>
            <dd className="m-0 font-black tabular-nums text-encre">{euros(x.montant)}</dd>
          </div>
        ))}
      </dl>
      <p className="m-0 text-xs text-texte-discret">{g.note}</p>
      {vat.depot && <Adjustments tva={vat} />}
    </section>
  );
}

function Adjustments({ tva: vat }: { tva: VatData }) {
  const r = vat.depot!.regularisations;
  const client = useQueryClient();
  const id = useId();
  const [grid, setGrid] = useState(r.grilles[0]?.code ?? "61");
  const [amount, setAmount] = useState("");
  const [reason, setReason] = useState("");
  const [errors, setErrors] = useState<{ montant?: string; motif?: string; server?: string }>({});
  const [announcement, setAnnouncement] = useState("");
  const [sending, setSending] = useState(false);
  const [toRemove, setToRemove] = useState<number | null>(null);
  const amountRef = useRef<HTMLInputElement>(null);
  const reasonRef = useRef<HTMLInputElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const block = useRef<HTMLElement>(null);
  // Le bouton remplacé ne garde pas le focus : il passe à « Confirmer », puis
  // revient à « Retirer » si l'on garde la régularisation.
  const previous = useRef<number | null>(null);
  useEffect(() => {
    const before = previous.current;
    previous.current = toRemove;
    const target = toRemove !== null ? `[data-confirm="${toRemove}"]` : before !== null ? `[data-remove="${before}"]` : null;
    if (target) block.current?.querySelector<HTMLElement>(target)?.focus();
  }, [toRemove]);
  if (!r.lignes.length && !r.modifiables) return null;

  const reread = () => client.invalidateQueries({ queryKey: ["administratif", "tva"] });

  const add = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    const cents = readPositifAmount(amount);
    const e2: typeof errors = {};
    if (cents === null) e2.montant = "Indique un montant positif, par exemple 29,50.";
    if (!reason.trim()) e2.motif = "Indique le motif de la régularisation.";
    setErrors(e2);
    if (e2.montant) return amountRef.current?.focus();
    if (e2.motif) return reasonRef.current?.focus();
    setSending(true);
    try {
      await addAdjustment({ structure_id: vat.filtres.structure_id, quarter: vat.filtres.trimestre.cle, grid: grid, amount_cents: cents!, reason: reason.trim() });
      await reread();
      setAmount("");
      setReason("");
      setAnnouncement("Régularisation ajoutée.");
    } catch (err) {
      const body = err instanceof ApiError ? (err.details.error as { messages?: string[]; message?: string } | undefined) : undefined;
      setErrors({ server: body?.messages?.join(" ") ?? body?.message ?? "La régularisation n'a pas pu être ajoutée. Réessaie." });
    } finally {
      setSending(false);
    }
  };

  const remove = async (adj: number) => {
    try {
      await removeAdjustment(adj);
      await reread();
      previous.current = null;
      setToRemove(null);
      setAnnouncement("Régularisation retirée.");
      requestAnimationFrame(() => title.current?.focus());
    } catch {
      setErrors({ server: "La régularisation n'a pas pu être retirée. Réessaie." });
    }
  };

  const field = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-encre ${focus}`;
  return (
    <section ref={block} aria-labelledby={`${id}-titre`} className={`${cardClass} flex flex-col gap-3 p-4`} data-testid="regularisations">
      <h3 ref={title} tabIndex={-1} id={`${id}-titre`} className="m-0 text-base font-black text-encre focus:outline-none">
        Régularisations
      </h3>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {r.lignes.length > 0 && (
        <ul className="m-0 list-none divide-y divide-encre/7 p-0">
          {r.lignes.map((l) => (
            <li key={l.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2 text-sm" data-testid="regularisation">
              <span className="font-mono text-xs font-bold text-texte-discret">[{l.grille}]</span>
              <span className="font-bold tabular-nums text-encre">{euros(l.montant)}</span>
              <span className="min-w-0 flex-1 break-words text-encre-douce">{l.motif}</span>
              {r.modifiables &&
                (toRemove === l.id ? (
                  <span className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      data-confirm={l.id}
                      onClick={() => void remove(l.id)}
                      aria-label={`Confirmer le retrait de la régularisation « ${l.motif} » (${euros(l.montant)}, grille ${l.grille})`}
                      className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
                    >
                      Confirmer le retrait
                    </button>
                    <button type="button" onClick={() => setToRemove(null)} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                      Garder
                    </button>
                  </span>
                ) : (
                  <button
                    type="button"
                    data-remove={l.id}
                    onClick={() => setToRemove(l.id)}
                    aria-label={`Retirer la régularisation « ${l.motif} » de ${euros(l.montant)} en grille ${l.grille}`}
                    className={`inline-flex min-h-11 items-center px-2 text-sm font-bold text-ton-erreur underline ${focus}`}
                  >
                    Retirer
                  </button>
                ))}
            </li>
          ))}
        </ul>
      )}
      {r.modifiables && (
        <form onSubmit={add} noValidate className="grid items-start gap-3 sm:grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)] xl:grid-cols-[minmax(0,1.4fr)_9rem_minmax(0,2fr)_auto]" aria-label="Ajouter une régularisation">
          {errors.server && (
            <p role="alert" className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm text-ton-erreur sm:col-span-2 xl:col-span-4">
              {errors.server}
            </p>
          )}
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret">
            Grille
            <select value={grid} onChange={(e) => setGrid(e.target.value)} className={`${field} border-filet-champ`}>
              {r.grilles.map((g) => (
                <option key={g.code} value={g.code}>
                  [{g.code}] {g.libelle}
                </option>
              ))}
            </select>
          </label>
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret">
            Montant (€)
            <input
              ref={amountRef}
              type="text"
              inputMode="decimal"
              autoComplete="off"
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
              aria-invalid={errors.montant ? true : undefined}
              aria-describedby={errors.montant ? `${id}-montant` : undefined}
              className={`${field} text-right tabular-nums ${errors.montant ? "border-alerte" : "border-filet-champ"}`}
            />
            {errors.montant && (
              <span id={`${id}-montant`} className="font-normal text-alerte">
                {errors.montant}
              </span>
            )}
          </label>
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret sm:col-span-2 xl:col-span-1">
            Motif
            <input
              ref={reasonRef}
              type="text"
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              placeholder="Ex. : écart du T2 après dépôt"
              aria-invalid={errors.motif ? true : undefined}
              aria-describedby={errors.motif ? `${id}-motif` : undefined}
              className={`${field} ${errors.motif ? "border-alerte" : "border-filet-champ"}`}
            />
            {errors.motif && (
              <span id={`${id}-motif`} className="font-normal text-alerte">
                {errors.motif}
              </span>
            )}
          </label>
          <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} self-end bg-encre text-white hover:bg-encre-douce`}>
            {sending ? "Ajout…" : "Ajouter"}
          </button>
        </form>
      )}
    </section>
  );
}

// ── La ventilation par taux ──────────────────────────────────────────────────

function Allocation({ tva: vat }: { tva: VatData }) {
  const v = vat.ventilation;
  const th = "whitespace-nowrap px-3 py-2 text-right text-xs font-bold text-texte-discret";
  const td = "whitespace-nowrap px-3 py-2 text-right tabular-nums";
  return (
    <section aria-labelledby="tva-ventilation" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-ventilation" className={sectionTitleClass}>
        Ventilation par taux
      </h2>
      {v.vide ? (
        <p className={`${cardClass} m-0 p-6 text-encre-douce`}>{v.vide}</p>
      ) : (
        <div className="-mx-4 overflow-x-auto px-4 lg:mx-0 lg:px-0">
          <table className={`${cardClass} min-w-full border-collapse text-sm`} data-testid="ventilation">
            <caption className="sr-only">Ventilation par taux</caption>
            <thead>
              <tr className="border-b border-encre/10">
                <th scope="col" className={`${th} text-left`}>
                  Taux
                </th>
                <th scope="col" className={th}>
                  Dépenses HT
                </th>
                <th scope="col" className={th}>
                  TVA dépenses
                </th>
                <th scope="col" className={th}>
                  Recettes HT
                </th>
                <th scope="col" className={th}>
                  TVA recettes
                </th>
              </tr>
            </thead>
            <tbody>
              {v.lignes.map((l) => (
                <tr key={l.taux} className="border-b border-encre/7">
                  <th scope="row" className="whitespace-nowrap px-3 py-2 text-left font-bold text-encre">
                    {l.libelle}
                  </th>
                  <td className={td}>{euros(l.depenses_ht)}</td>
                  <td className={td}>{euros(l.depenses_tva)}</td>
                  <td className={td}>{euros(l.recettes_ht)}</td>
                  <td className={td}>{euros(l.recettes_tva)}</td>
                </tr>
              ))}
            </tbody>
            <tfoot>
              <tr className="border-t-2 border-encre/10 font-bold">
                <th scope="row" className="px-3 py-2 text-left">
                  Total
                </th>
                <td className={td}>{euros(v.total.depenses_ht)}</td>
                <td className={td}>{euros(v.total.depenses_tva)}</td>
                <td className={td}>{euros(v.total.recettes_ht)}</td>
                <td className={td}>{euros(v.total.recettes_tva)}</td>
              </tr>
            </tfoot>
          </table>
        </div>
      )}
    </section>
  );
}

// ── Le dépôt ─────────────────────────────────────────────────────────────────

function Upload({ tva: vat }: { tva: VatData }) {
  const d = vat.depot!;
  const decl = d.declaration;
  // Un solde en faveur du hub : le fichier peut demander la restitution du crédit (v1).
  const [refund, setRefund] = useState(false);
  return (
    <section aria-labelledby="tva-depot" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-depot" tabIndex={-1} className={`${sectionTitleClass} focus:outline-none`}>
        Dépôt sur Intervat
      </h2>
      <div className={`${cardClass} flex flex-col gap-3 p-4 text-sm`} data-testid="depot">
        {decl ? (
          <>
            <p className={`m-0 font-bold ${decl.en_retard ? "text-ton-erreur" : "text-ton-succes"}`}>
              Déposée le {longDay(decl.filed_on)}, {decl.en_retard ? `après l'échéance du ${longDay(decl.due_on)}` : `dans les délais (échéance le ${longDay(decl.due_on)})`}.
            </p>
            <p className="m-0 text-encre-douce">
              {decl.a_payer ? `Solde déposé : ${euros(decl.balance_cents)} à payer` : `Solde déposé : ${euros(-decl.balance_cents)} en ta faveur`}
              {decl.restitution_requested && " · restitution demandée"}
              {decl.a_payer && (decl.payee && decl.paid_on ? ` · payée le ${longDay(decl.paid_on)}` : " · paiement pas encore inscrit")}
            </p>
            {decl.ecarts.length > 0 && (
              <div className="rounded-xl border border-ton-attention/20 bg-tuile-ble p-3 text-ton-attention" data-testid="ecarts">
                <p className="m-0 font-bold">Des pièces ont changé depuis le dépôt</p>
                <ul className="m-0 mt-1 list-none p-0">
                  {decl.ecarts.map((e) => (
                    <li key={e.code} className="tabular-nums">
                      [{e.code}] {e.libelle} : {euros(e.depose)} déposés, {euros(e.calcule)} aujourd'hui
                    </li>
                  ))}
                </ul>
                <p className="m-0 mt-1 text-xs">L'écart se régularise dans la déclaration suivante (grilles 61 et 62).</p>
              </div>
            )}
          </>
        ) : (
          <>
            <p className={`m-0 font-bold ${d.echeance_passee ? "text-ton-erreur" : "text-encre"}`} data-testid="echeance">
              {d.echeance_passee
                ? `L'échéance du ${longDay(d.echeance)} est passée : la déclaration n'est pas inscrite comme déposée.`
                : `À déposer et à payer au plus tard le ${longDay(d.echeance)}.`}
            </p>
            <p className="m-0 max-w-3xl text-texte-discret" data-testid="aide-depot">
              Télécharge le fichier, charge-le sur Intervat (« Déposer une déclaration », puis « Charger un fichier »), relis et envoie. Inscris ensuite le dépôt ici : les grilles sont figées telles qu'elles sont parties.
            </p>
            {!vat.completude.prete && <p className="m-0 text-ton-attention">Des contrôles restent ouverts : à regarder avant de déposer.</p>}
          </>
        )}
        {d.intervat.pret ? null : (
          <p className="m-0 text-ton-erreur" data-testid="intervat-manques">
            {d.intervat.manques.join(" ")}{" "}
            <AppLink url={vat.liens.structures} className={`inline-flex min-h-11 items-center ${linkClass}`}>
              Compléter la structure
            </AppLink>
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          {d.intervat.pret && (
            <a href={refund && vat.liens.intervat_restitution ? vat.liens.intervat_restitution : vat.liens.intervat} className={`${buttonClass} bg-encre text-white`}>
              {decl ? "Retélécharger le fichier Intervat" : "Télécharger le fichier Intervat"}
            </a>
          )}
          {d.intervat.pret && !decl && vat.liens.intervat_restitution && (
            <label className="flex min-h-11 items-center gap-2 text-sm text-encre">
              <input type="checkbox" checked={refund} onChange={(e) => setRefund(e.target.checked)} className="h-5 w-5 accent-prune" />
              Demander la restitution du crédit
            </label>
          )}
        </div>
        {vat.gestes.deposer && <UploadActions tva={vat} restitution={refund && !decl && vat.synthese.solde < 0} />}
      </div>
    </section>
  );
}

// Inscrire le dépôt (grilles figées), noter le paiement, retirer une inscription
// erronée : les gestes de la v1 (`tva#declare`, `update_declaration`,
// `destroy_declaration`), réservés aux admins du hub, ici dans la page.
function uploadErrorMessage(err: unknown, defaultValue: string) {
  const body = err instanceof ApiError ? (err.details.error as { messages?: string[]; message?: string } | undefined) : undefined;
  return body?.messages?.join(" ") ?? body?.message ?? defaultValue;
}

const todayIso = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

function UploadActions({ tva: vat, restitution: refund }: { tva: VatData; restitution: boolean }) {
  const decl = vat.depot!.declaration;
  const client = useQueryClient();
  const id = useId();
  const [date, setDate] = useState(() => (decl ? (decl.paid_on ?? "") : todayIso()));
  const [notes, setNotes] = useState(decl?.notes ?? "");
  // Le formulaire reste monté quand le dépôt s'inscrit ou se retire (son annonce
  // et son focus avec) : la date et les notes repartent alors de la déclaration
  // (v1 : « Payée le » montre `paid_on`, vide tant que la TVA n'est pas payée).
  const [declView, setDeclView] = useState(decl?.id ?? null);
  if (declView !== (decl?.id ?? null)) {
    setDeclView(decl?.id ?? null);
    setDate(decl ? (decl.paid_on ?? "") : todayIso());
    setNotes(decl?.notes ?? "");
  }
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const [removal, setRemoval] = useState(false);
  const alert = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);
  const aria = error ? { "aria-invalid": true as const, "aria-describedby": `${id}-erreur` } : {};
  const field = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
  const label = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
  // Le formulaire change de nature avec le dépôt (il s'inscrit, puis se suit) : le focus
  // va au titre de la section, jamais au BODY.
  const toTitle = () => requestAnimationFrame(() => document.getElementById("tva-depot")?.focus());

  const act = async (action: () => Promise<unknown>, success: string, defaultValue: string) => {
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      await action();
      await client.invalidateQueries({ queryKey: ["administratif", "tva"] });
      setAnnouncement(success);
      setRemoval(false);
      toTitle();
    } catch (err) {
      setError(uploadErrorMessage(err, defaultValue));
    } finally {
      setSending(false);
    }
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (decl) {
      void act(
        () => noteUploadPayment(decl.id, decl.a_payer && date ? { paid_on: date, notes } : { notes }),
        "Dépôt mis à jour.",
        "Le dépôt n'a pas pu être mis à jour. Réessaie.",
      );
    } else {
      void act(
        () => registerUpload({ structure_id: vat.filtres.structure_id, quarter: vat.filtres.trimestre.cle, filed_on: date, notes, restitution: refund }),
        `Dépôt du ${vat.filtres.trimestre.libelle} inscrit.`,
        "Le dépôt n'a pas pu être inscrit. Réessaie.",
      );
    }
  };

  return (
    <div className="flex flex-col gap-3 border-t border-encre/7 pt-4" data-testid="gestes-depot">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <form onSubmit={send} aria-label={decl ? "Suivre le dépôt" : "Inscrire le dépôt"} noValidate className="grid items-end gap-4 sm:grid-cols-3">
        {error && (
          <p ref={alert} id={`${id}-erreur`} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm font-bold text-ton-erreur focus:outline-none sm:col-span-3">
            {error}
          </p>
        )}
        {(!decl || decl.a_payer) && (
          <label className={label}>
            {decl ? "Payée le" : "Déposée le"}
            <input type="date" value={date} onChange={(e) => setDate(e.target.value)} className={field} {...aria} />
          </label>
        )}
        <label className={`${label} ${!decl || decl.a_payer ? "sm:col-span-2" : "sm:col-span-3"}`}>
          Notes
          <input value={notes} onChange={(e) => setNotes(e.target.value)} placeholder={decl ? undefined : "Référence du dépôt, remarque"} className={field} />
        </label>
        <div className="flex flex-wrap items-center gap-3 sm:col-span-3">
          <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {sending ? "Enregistrement…" : decl ? "Enregistrer" : "Inscrire le dépôt"}
          </button>
          {!decl && <span className="text-xs text-texte-discret">Les grilles d'aujourd'hui sont figées à l'inscription : ce qui change ensuite se régularise au trimestre suivant.</span>}
        </div>
      </form>
      {decl &&
        (removal ? (
          <div className="flex flex-wrap items-center gap-2" role="group" aria-label="Retirer l'inscription du dépôt">
            <span className="text-sm text-encre">Retirer l'inscription du dépôt du {vat.filtres.trimestre.libelle} ? Les grilles figées sont perdues.</span>
            <button type="button" onClick={() => void act(() => removeUpload(decl.id), "Inscription du dépôt retirée.", "L'inscription n'a pas pu être retirée. Réessaie.")} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}>
              Confirmer le retrait
            </button>
            <button type="button" onClick={() => setRemoval(false)} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
              Garder
            </button>
          </div>
        ) : (
          <button type="button" onClick={() => setRemoval(true)} className={`inline-flex min-h-11 items-center self-start px-2 text-xs font-bold text-ton-erreur underline ${focus}`}>
            Retirer l'inscription du dépôt
          </button>
        ))}
    </div>
  );
}
