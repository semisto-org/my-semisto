import { useEffect, useId, useRef } from "react";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  searchContacts,
  searchProjects,
  saveField,
  euros,
  deleteExpense,
  useExpense,
  useExpenses,
  useExpenseForm,
  type ExpenseRecord,
  type ExpenseRow,
  type ExpenseList,
  type ExpenseOptions,
} from "../../api/administration";
import { button as buttonClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { ExpenseForm, type Reconciled } from "./ExpenseForm";
import {
  RecordLoading,
  Close,
  Filters,
  Journal,
  Receipt,
  Receipts,
  OpeningLabel,
  Transactions,
  Tabs,
  OpenDetail,
  Deletion,
  EmptyState,
  withIt as withBase,
  editableFields,
  day,
  useRememberedFilters,
  useRecordTable,
  useRecordTitle,
  type Go,
  type Cells,
  type Screen,
  reconciliationBack,
} from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";
import { Empty } from "../../ui/Empty";

// v2 : les Dépenses d'Administratif (v1 `administratio/expenses`, dont la liste et la fiche redirigent ici ; les filtres sont retenus d'une visite à l'autre, `useRememberedFilters`). Les onglets
// de statut comptés dans les autres filtres, les filtres de la v1 (mêmes
// paramètres d'adresse), le tableau aux colonnes choisies par la personne et
// aux cellules qui se modifient sur place, ses totaux sur tout le filtre, et le
// tiroir (`?record=`, un lien qui se partage) : la fiche d'une pièce, son
// journal et sa suppression ; Modifier (`&mode=edit`), Dupliquer
// (`?record=new&duplicate=`) et Nouvelle dépense (`?record=new`).

const SCREEN: Screen = {
  base: "/administration/expenses",
  memory: "expenses",
  singulier: "dépense",
  plural: "dépenses",
  allocated: "depenses",
  Name: "Dépense",
  recherche: "Libellé, fournisseur, catégorie",
  vide: "Enregistre ici les factures, frais et autres sorties d'argent du hub.",
};
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(SCREEN.base, params, changements);

const STATUSES: Record<string, string> = {
  planned: "bg-encre/7 text-encre-douce",
  processing: "bg-tuile-ble text-ton-attention",
  ready_for_payment: "bg-tuile-lavande text-prune",
  paid: "bg-tuile-pousse text-ton-succes",
};

export function Expenses() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const ready = useRememberedFilters("expenses", lens === true);
  const query = useExpenses(params, lens === true && ready);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const edit = params.get("mode") === "edit";
  const duplicate = Number(params.get("duplicate")) || null;
  // Le mouvement du Rapprochement dont on crée la dépense (`?record=new&from=`).
  const from = fresh ? Number(params.get("from")) || null : null;
  const t = useRecordTable({ screen: SCREEN, liste: query.data, cle: "depenses", recordKey: "depense", saveField });
  const form = useExpenseForm({ actif: lens === true && t.listes });
  const cell: Cells<ExpenseRow, ExpenseOptions> = { ...t.cellule, options: form.data?.options ?? null };
  // Un écran qui mène ici après un geste (Peppol : « Créer la dépense ») passe
  // son message dans l'état de navigation ; on le dit une fois, la liste là.
  const venue = useLocation();
  const received = (venue.state as { annonce?: string } | null)?.annonce;
  const dite = useRef<string | null>(null);
  const { setAnnouncement } = t;
  const loaded = query.data !== undefined;
  useEffect(() => {
    if (!received || !loaded || dite.current === venue.key) return;
    dite.current = venue.key;
    setAnnouncement(received);
  }, [received, loaded, venue.key, setAnnouncement]);

  return (
    <AdministrationFrame
      titre="Dépenses"
      screen="expenses"
      lentille={lens}
      query={query}
      subtitle={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
      actions={(l) => (
        <>
          {/* La boîte Peppol se relève depuis son écran (v1 : le bouton « Récupérer » de la liste). */}
          <a href={l.liens.peppol} className={`${buttonClass} border border-encre/15 bg-white text-encre hover:bg-canevas`}>
            {l.peppol_a_traiter === 0 ? "Factures Peppol" : l.peppol_a_traiter === 1 ? "1 facture Peppol à traiter" : `${l.peppol_a_traiter} factures Peppol à traiter`}
          </a>
          <Link to={withIt(params, { record: "new", mode: null, duplicate: null, from: null })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouvelle dépense
          </Link>
        </>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {t.annonce}
          </p>
          <Tabs screen={SCREEN} liste={l} />
          <Filters screen={SCREEN} liste={l} />
          {l.lignes.length === 0 ? (
            <EmptyState screen={SCREEN} liste={l} />
          ) : (
            <>
              {l.tronque && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.plafond.toLocaleString("fr-BE")} dépenses les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Table<ExpenseRow>
                legende="Dépenses"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cell)}
                lignes={l.lignes}
                cle={(d) => d.id}
                current={record}
                labelFooter={`Total · ${l.total === 1 ? "1 dépense" : `${l.total.toLocaleString("fr-BE")} dépenses`}`}
                onColumns={t.setColumns}
                onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null, duplicate: null }))}
                ouvrir={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null, duplicate: null })} nom={d.name} />}
              />
            </>
          )}
          {(record !== null || fresh) && (
            <ExpenseDrawer
              id={record}
              modifier={edit}
              dupliquer={fresh ? duplicate : null}
              depuis={from}
              titre={l.lignes.find((d) => d.id === record)?.name ?? null}
              go={(changements) => navigate(withIt(params, { mode: null, duplicate: null, from: null, ...changements }), { replace: true })}
              toReconciliation={(announcement) => navigate(reconciliationBack(params), { replace: true, state: { annonce: announcement } })}
              announce={t.setAnnouncement}
              onClose={t.closeDrawer}
              onDeleted={t.deleted}
              retour={t.retour}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function definitions(list: ExpenseList, params: URLSearchParams, cell: Cells<ExpenseRow, ExpenseOptions>): Record<string, DefinitionColumn<ExpenseRow>> {
  const o = cell.options;
  const editable = editableFields<ExpenseRow>(list.colonnes.libelles, cell);
  const severalRate = (d: ExpenseRow) => (d.multi_taux ? "plusieurs taux : se modifie depuis la fiche" : null);
  const open = (d: ExpenseRow) => <OpeningLabel to={withIt(params, { record: String(d.id), mode: null, duplicate: null })} nom={d.name} />;
  const supplier = (d: ExpenseRow) =>
    d.supplier || d.especes ? (
      <span className="flex min-w-0 items-center gap-1.5">
        {d.supplier && (
          <AppLink url={d.supplier.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.supplier.nom}
          </AppLink>
        )}
        {d.especes && <span className="flex-none rounded-md bg-tuile-ble px-1.5 text-xs font-bold text-ton-attention">Espèces</span>}
      </span>
    ) : null;
  const poles = (d: ExpenseRow) =>
    d.poles.length ? (
      <span className="flex gap-1">
        {d.poles.map((p) => (
          <span key={p.id} className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">
            {p.nom}
          </span>
        ))}
      </span>
    ) : null;
  const status = (d: ExpenseRow) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUSES[d.status.cle] ?? STATUSES.planned}`}>{d.status.libelle}</span>;

  return {
    date: { render: editable("date", "invoice_date", (d) => day(d.date), (d) => d.valeurs.invoice_date ?? "", { type: "date" }) },
    number: { render: (d) => d.number && <span className="font-mono text-xs text-encre-douce">{d.number}</span> },
    allocation: { render: (d) => (d.allocation ? "Oui" : "Non") },
    supplier: {
      render: editable("supplier", "supplier_contact_id", supplier, (d) => d.valeurs.supplier_contact_id ?? "", { type: "recherche", search: searchContacts, vide: "Aucun fournisseur" }, {
        trigger: "crayon",
        libelle: (d) => (d.valeurs.supplier_contact_id ? (d.supplier?.nom ?? null) : null),
      }),
    },
    name: { render: editable("name", "name", open, (d) => d.valeurs.name, { type: "texte" }, { trigger: "crayon" }) },
    category: { render: editable("category", "category", (d) => d.category, (d) => d.valeurs.category, { type: "texte", suggestions: o?.categories }) },
    poles: { render: editable("poles", "pole_ids", poles, (d) => d.valeurs.pole_ids, o && { type: "multiple", options: o.poles }) },
    project: {
      render: editable("project", "project_id", (d) => d.project.join(", "), (d) => d.valeurs.project_id ?? "", { type: "recherche", search: (q, signal) => searchProjects(q, signal), vide: "Aucun projet" }, {
        figee: (d) => (d.valeurs.plusieurs_projets ? "plusieurs projets : se répartit depuis la fiche" : null),
        libelle: (d) => (d.valeurs.project_id ? (d.project[0] ?? null) : null),
      }),
    },
    amount_excl_vat: {
      right: true,
      render: editable("amount_excl_vat", "amount_excl_vat", (d) => euros(d.amount_excl_vat), (d) => d.valeurs.amount_excl_vat, { type: "montant" }, { figee: severalRate }),
      total: euros(list.totaux.amount_excl_vat),
    },
    vat_rate: {
      render: editable(
        "vat_rate",
        "vat_rate",
        (d) => (
          <span className="text-xs text-encre-douce">
            {d.vat_rate}
            {d.multi_taux && <span className="ml-1 rounded-md bg-tuile-lavande px-1.5 font-bold text-prune">Multi-taux</span>}
          </span>
        ),
        (d) => d.valeurs.vat_rate,
        o && { type: "choix", options: o.taux },
        { figee: severalRate },
      ),
    },
    status: { render: editable("status", "status", status, (d) => d.valeurs.status, o && { type: "choix", options: o.statuts }) },
    payment_date: { render: editable("payment_date", "payment_date", (d) => day(d.payment_date), (d) => d.valeurs.payment_date ?? "", { type: "date" }) },
    payment_type: { render: editable("payment_type", "payment_type", (d) => d.payment_type, (d) => d.valeurs.payment_type, o && { type: "choix", options: o.paiements }) },
    piece: { render: (d) => <Receipt ligne={d} recordLink={withIt(params, { record: String(d.id), mode: null, duplicate: null })} /> },
    total_incl_vat: {
      right: true,
      render: editable(
        "total_incl_vat",
        "total_incl_vat",
        (d) => <span className="font-bold text-encre">{euros(d.total_incl_vat)}</span>,
        (d) => d.valeurs.total_incl_vat,
        { type: "montant" },
        { figee: severalRate },
      ),
      total: euros(list.totaux.total_incl_vat),
    },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

// Le tiroir : la fiche (`id`), son formulaire (`modifier`), ou une nouvelle
// dépense (`id` nul, éventuellement la copie de `dupliquer`). `titre` : le
// libellé de la rangée, pour nommer le tiroir pendant le chargement.
function ExpenseDrawer({
  id,
  modifier: edit,
  dupliquer: duplicate,
  depuis: from,
  titre: title,
  go,
  toReconciliation,
  announce,
  onClose,
  onDeleted,
  retour: back,
}: {
  id: number | null;
  modifier: boolean;
  dupliquer: number | null;
  depuis: number | null;
  titre: string | null;
  go: Go;
  toReconciliation: (announcement: string) => void;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const query = useExpense(id !== null && !edit ? id : null);
  const titleId = useId();
  const saved = (record: ExpenseRecord, created: boolean, reconciliation?: Reconciled) => {
    const name = record.libelle ?? "Sans libellé";
    if (reconciliation?.fait) {
      // Née d'un mouvement et rapprochée : retour au Rapprochement, sur le mouvement suivant.
      toReconciliation(`Dépense « ${name} » créée et rapprochée du mouvement.`);
      return;
    }
    announce(
      reconciliation
        ? `Dépense « ${name} » créée, mais le rapprochement a échoué : ${reconciliation.message}`
        : created
          ? `Dépense « ${name} » créée.`
          : "Dépense enregistrée.",
    );
    go({ record: String(record.id) });
  };
  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      {id === null || edit ? (
        <ExpenseForm
          id={id}
          dupliquer={duplicate}
          depuis={from}
          titleId={titleId}
          entete={<Close onClose={onClose} />}
          onSaved={saved}
          onCancel={() => (id === null ? onClose() : go({ record: String(id) }))}
        />
      ) : query.data ? (
        <RecordView key={query.data.id} fiche={query.data} titleId={titleId} go={go} announce={announce} onClose={onClose} onDeleted={() => onDeleted(query.data!.id)} />
      ) : (
        <RecordLoading titleId={titleId} titre={title ?? "Dépense"} erreur={query.isError ? "Impossible de charger cette dépense." : null} onClose={onClose} />
      )}
    </SideDrawer>
  );
}

function RecordView({
  fiche: record,
  titleId,
  go,
  announce,
  onClose,
  onDeleted,
}: {
  fiche: ExpenseRecord;
  titleId: string;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const dt = "text-xs text-texte-discret";
  const title = useRecordTitle();
  return (
    <article className="flex flex-col" data-testid="fiche-depense">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {record.numero && <span className="font-mono">{record.numero}</span>}
          <span className={`rounded-full px-2 py-0.5 font-bold ${STATUSES[record.statut.cle] ?? STATUSES.planned}`}>{record.statut.libelle}</span>
          {record.fournisseur && (
            <AppLink url={record.fournisseur.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {record.fournisseur.nom}
            </AppLink>
          )}
          {record.especes && <span className="rounded-md bg-tuile-ble px-1.5 font-bold text-ton-attention">Espèces</span>}
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.libelle ?? "Sans libellé"}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(record.ttc_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">
          HT {euros(record.ht_cents)} · TVA {euros(record.tva_cents)} ({record.taux})
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          <button type="button" onClick={() => go({ record: String(record.id), mode: "edit" })} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
            Modifier
          </button>
          <button type="button" onClick={() => go({ record: "new", duplicate: String(record.id) })} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
            Dupliquer
          </button>
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {record.lignes.length > 0 && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">Lignes</h3>
            <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0 text-sm">
              {record.lignes.map((l, i) => (
                <li key={i} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                  <span className="min-w-0 break-words">{l.libelle ?? "Sans libellé"}</span>
                  <span className="flex-none tabular-nums">
                    {l.taux} · <strong>{euros(l.ht_cents)}</strong>
                  </span>
                </li>
              ))}
            </ul>
          </section>
        )}

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date de facture</dt>
            <dd className="m-0 tabular-nums">{day(record.date_facture) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Date de paiement</dt>
            <dd className="m-0 tabular-nums">{day(record.date_paiement) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Catégorie</dt>
            <dd className="m-0">{record.categorie ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Pôles</dt>
            <dd className="m-0">{record.poles.length ? record.poles.map((p) => p.nom).join(", ") : <Empty />}</dd>
          </div>
          {record.structure && (
            <div>
              <dt className={dt}>Structure</dt>
              <dd className="m-0">{record.structure}</dd>
            </div>
          )}
          {record.ventilation.length > 0 && (
            <div className="col-span-2">
              <dt className={dt}>Ventilation par projet</dt>
              <dd className="m-0">{record.ventilation.map((v) => `${v.projet ?? "Projet retiré"} : ${euros(v.montant_cents)}`).join(" · ")}</dd>
            </div>
          )}
        </dl>


        <Receipts fiche={record} />
        <Transactions fiche={record} />
        <Journal journal={record.journal} />
        <Deletion screen={SCREEN} fiche={record} supprimer={deleteExpense} announce={announce} onDeleted={onDeleted} />
      </div>
    </article>
  );
}
