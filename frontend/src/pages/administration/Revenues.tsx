import { useId } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import {
  searchContacts,
  searchProjects,
  saveRevenueField,
  euros,
  deleteRevenue,
  useRevenueForm,
  useRevenue,
  useRevenues,
  type RevenueRecord,
  type RevenueRow,
  type RevenueList,
  type RevenueOptions,
} from "../../api/administration";
import { button as buttonClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { RevenueForm } from "./RevenueForm";
import type { Reconciled } from "./ExpenseForm";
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
  link as linkClass,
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

// v2 : les Recettes d'Administratif (v1 `administratio/revenues`), sur le
// patron des Dépenses : onglets À encaisser, Brouillons, Encaissées ; les
// filtres de la v1 ; le tableau aux colonnes choisies et aux cellules qui se
// modifient sur place ; le tiroir (`?record=`) avec la fiche (client, facture
// de vente et son envoi Peppol, contribution au fonctionnement, origine
// interne), Modifier, Dupliquer (ou Dupliquer la facture) et Nouvelle recette.

const SCREEN: Screen = {
  base: "/administration/revenues",
  memory: "revenues",
  singulier: "recette",
  plural: "recettes",
  allocated: "recettes",
  Name: "Recette",
  recherche: "Libellé, client, catégorie",
  vide: "Enregistre ici les ventes, subsides, dons et autres entrées d'argent du hub.",
};
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(SCREEN.base, params, changements);

// Les couleurs de statut de la v1 (`REVENUE_STATUS_BADGE`).
const STATUSES: Record<string, string> = {
  draft: "bg-encre/7 text-encre-douce",
  confirmed: "bg-tuile-lavande text-prune",
  received: "bg-tuile-pousse text-ton-succes",
};

export function Revenues() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const ready = useRememberedFilters("revenues", lens === true);
  const query = useRevenues(params, lens === true && ready);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const edit = params.get("mode") === "edit";
  const duplicate = Number(params.get("duplicate")) || null;
  // Le mouvement du Rapprochement dont on crée la recette (`?record=new&from=`).
  const from = fresh ? Number(params.get("from")) || null : null;
  const t = useRecordTable({ screen: SCREEN, liste: query.data, cle: "recettes", recordKey: "recette", saveField: saveRevenueField });
  const form = useRevenueForm({ actif: lens === true && t.listes });
  const cell: Cells<RevenueRow, RevenueOptions> = { ...t.cellule, options: form.data?.options ?? null };

  return (
    <AdministrationFrame
      titre="Recettes"
      screen="revenues"
      lentille={lens}
      query={query}
      subtitle={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
      actions={() => (
        <Link to={withIt(params, { record: "new", mode: null, duplicate: null, from: null })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouvelle recette
        </Link>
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
                  Les {l.plafond.toLocaleString("fr-BE")} recettes les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Table<RevenueRow>
                legende="Recettes"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cell)}
                lignes={l.lignes}
                cle={(d) => d.id}
                current={record}
                labelFooter={`Total · ${l.total === 1 ? "1 recette" : `${l.total.toLocaleString("fr-BE")} recettes`}`}
                onColumns={t.setColumns}
                onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null, duplicate: null }))}
                ouvrir={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null, duplicate: null })} nom={d.name} />}
              />
            </>
          )}
          {(record !== null || fresh) && (
            <RevenueDrawer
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

function definitions(list: RevenueList, params: URLSearchParams, cell: Cells<RevenueRow, RevenueOptions>): Record<string, DefinitionColumn<RevenueRow>> {
  const o = cell.options;
  const editable = editableFields<RevenueRow>(list.colonnes.libelles, cell);
  const severalRate = (d: RevenueRow) => (d.multi_taux ? "plusieurs taux : se modifie depuis la fiche" : null);
  const record = (d: RevenueRow) => withIt(params, { record: String(d.id), mode: null, duplicate: null });
  const client = (d: RevenueRow) =>
    d.client || d.especes ? (
      <span className="flex min-w-0 items-center gap-1.5">
        {d.client && (
          <AppLink url={d.client.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.client.nom}
          </AppLink>
        )}
        {d.especes && <span className="flex-none rounded-md bg-tuile-ble px-1.5 text-xs font-bold text-ton-attention">Espèces</span>}
      </span>
    ) : null;
  const pole = (d: RevenueRow) => d.pole && <span className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">{d.pole.nom}</span>;
  const status = (d: RevenueRow) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUSES[d.status.cle] ?? STATUSES.draft}`}>{d.status.libelle}</span>;

  return {
    date: { render: editable("date", "date", (d) => day(d.date), (d) => d.valeurs.date ?? "", { type: "date" }) },
    number: { render: (d) => d.number && <span className="font-mono text-xs text-encre-douce">{d.number}</span> },
    allocation: { render: (d) => (d.allocation ? "Oui" : "Non") },
    pole: { render: editable("pole", "pole_id", pole, (d) => d.valeurs.pole_id ?? "", o && { type: "choix", options: o.poles, vide: "Sans pôle" }) },
    amount_excl_vat: {
      right: true,
      render: editable("amount_excl_vat", "amount_excl_vat", (d) => euros(d.amount_excl_vat), (d) => d.valeurs.amount_excl_vat, { type: "montant" }, { figee: severalRate }),
      total: euros(list.totaux.amount_excl_vat),
    },
    category: { render: editable("category", "category", (d) => d.category, (d) => d.valeurs.category, { type: "texte", suggestions: o?.categories }) },
    name: { render: editable("name", "name", (d) => <OpeningLabel to={record(d)} nom={d.name} />, (d) => d.valeurs.name, { type: "texte" }, { trigger: "crayon" }) },
    client: {
      render: editable("client", "contact_id", client, (d) => d.valeurs.contact_id ?? "", { type: "recherche", search: searchContacts, vide: "Aucun client" }, {
        trigger: "crayon",
        libelle: (d) => (d.valeurs.contact_id ? (d.client?.nom ?? null) : null),
      }),
    },
    project: {
      render: editable("project", "project_id", (d) => d.project.join(", "), (d) => d.valeurs.project_id ?? "", { type: "recherche", search: (q, signal) => searchProjects(q, signal), vide: "Aucun projet" }, {
        figee: (d) => (d.valeurs.plusieurs_projets ? "plusieurs projets : se répartit depuis la fiche" : null),
        libelle: (d) => (d.valeurs.project_id ? (d.project[0] ?? null) : null),
      }),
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
    received_at: { render: editable("received_at", "received_at", (d) => day(d.received_at), (d) => d.valeurs.received_at ?? "", { type: "date" }) },
    payment_method: { render: editable("payment_method", "payment_method", (d) => d.payment_method, (d) => d.valeurs.payment_method, o && { type: "choix", options: o.encaissements }) },
    piece: { render: (d) => <Receipt ligne={d} recordLink={record(d)} /> },
    total_incl_vat: {
      right: true,
      render: editable(
        "total_incl_vat",
        "total_incl_vat",
        (d) => (
          <span className="flex flex-col items-end">
            <span className="font-bold text-encre">{euros(d.total_incl_vat)}</span>
            {d.contribution !== null && d.contribution > 0 && <span className="text-xs font-normal text-texte-discret">dont {euros(d.contribution)} de contribution</span>}
          </span>
        ),
        (d) => d.valeurs.total_incl_vat,
        { type: "montant" },
        { figee: severalRate },
      ),
      total: euros(list.totaux.total_incl_vat),
    },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

// La fiche (`id`), son formulaire (`modifier`), ou une nouvelle recette (`id`
// nul, éventuellement la copie de `dupliquer`).
function RevenueDrawer({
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
  const query = useRevenue(id !== null && !edit ? id : null);
  const titleId = useId();
  const saved = (record: RevenueRecord, created: boolean, reconciliation?: Reconciled) => {
    const name = record.libelle ?? "Sans libellé";
    if (reconciliation?.fait) {
      // Née d'un mouvement et rapprochée : retour au Rapprochement, sur le mouvement suivant.
      toReconciliation(`Recette « ${name} » créée et rapprochée du mouvement.`);
      return;
    }
    announce(
      reconciliation
        ? `Recette « ${name} » créée, mais le rapprochement a échoué : ${reconciliation.message}`
        : created
          ? `Recette « ${name} » créée.`
          : "Recette enregistrée.",
    );
    go({ record: String(record.id) });
  };
  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      {id === null || edit ? (
        <RevenueForm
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
        <RecordLoading titleId={titleId} titre={title ?? "Recette"} erreur={query.isError ? "Impossible de charger cette recette." : null} onClose={onClose} />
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
  fiche: RevenueRecord;
  titleId: string;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const dt = "text-xs text-texte-discret";
  const title = useRecordTitle();
  const sending = record.facture?.envoi;
  const secondary = `${buttonClass} border border-encre/10 bg-white text-encre`;
  return (
    <article className="flex flex-col" data-testid="fiche-recette">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {record.numero && <span className="font-mono">{record.numero}</span>}
          <span className={`rounded-full px-2 py-0.5 font-bold ${STATUSES[record.statut.cle] ?? STATUSES.draft}`}>{record.statut.libelle}</span>
          {record.client && (
            <AppLink url={record.client.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {record.client.nom}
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
        <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 text-sm" data-testid="facture">
          {record.facture ? (
            <>
              <AppLink url={record.facture.url} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                {record.facture.libelle}
              </AppLink>
              {sending?.statut && (
                <span className="text-xs text-encre-douce">
                  {sending.canal ? `${sending.canal} : ` : ""}
                  {sending.statut.libelle}
                </span>
              )}
            </>
          ) : (
            record.emettre_facture && (
              <AppLink url={record.emettre_facture} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                Émettre une facture
              </AppLink>
            )
          )}
          {record.peppol && <span className="rounded-md bg-fond-vide px-1.5 text-xs font-bold text-encre-douce">Reprise de Billit (Peppol)</span>}
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          <button type="button" onClick={() => go({ record: String(record.id), mode: "edit" })} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
            Modifier
          </button>
          {/* v1 : une recette facturée se duplique par sa facture (un brouillon neuf). */}
          {record.liens.dupliquer_facture ? (
            <AppLink url={record.liens.dupliquer_facture} className={secondary}>
              Dupliquer la facture
            </AppLink>
          ) : (
            <button type="button" onClick={() => go({ record: "new", duplicate: String(record.id) })} className={secondary}>
              Dupliquer
            </button>
          )}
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
            <dt className={dt}>Date</dt>
            <dd className="m-0 tabular-nums">{day(record.date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Date d'encaissement</dt>
            <dd className="m-0 tabular-nums">{day(record.date_encaissement) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Mode d'encaissement</dt>
            <dd className="m-0">{record.mode_encaissement}</dd>
          </div>
          <div>
            <dt className={dt}>Catégorie</dt>
            <dd className="m-0">{record.categorie ?? <Empty />}</dd>
          </div>
          {record.rubrique && (
            <div>
              <dt className={dt}>Rubrique des comptes annuels</dt>
              <dd className="m-0">{record.rubrique}</dd>
            </div>
          )}
          <div>
            <dt className={dt}>Pôle</dt>
            <dd className="m-0">{record.pole?.nom ?? <Empty />}</dd>
          </div>
          {record.structure && (
            <div>
              <dt className={dt}>Structure</dt>
              <dd className="m-0">{record.structure}</dd>
            </div>
          )}
          <div>
            <dt className={dt}>Contribution au fonctionnement</dt>
            <dd className="m-0 tabular-nums">{record.contribution_cents ? euros(record.contribution_cents) : <Empty />}</dd>
          </div>
          {record.ventilation.length > 0 && (
            <div className="col-span-2">
              <dt className={dt}>Ventilation par projet</dt>
              <dd className="m-0">{record.ventilation.map((v) => `${v.projet ?? "Projet retiré"} : ${euros(v.montant_cents)}`).join(" · ")}</dd>
            </div>
          )}
          {record.inscriptions && (
            <div className="col-span-2">
              <dt className={dt}>Recette d'inscriptions</dt>
              <dd className="m-0">Déjà comptée dans Academy par les paiements des inscriptions.</dd>
            </div>
          )}
        </dl>

        <Receipts
          fiche={record}
          apres={record.origine_interne && !record.justificatifs.length ? <p className="m-0 text-sm text-encre-douce">{record.origine_interne}. Pas de justificatif attendu.</p> : undefined}
        />
        <Transactions fiche={record} />
        <Journal journal={record.journal} />
        <Deletion screen={SCREEN} fiche={record} supprimer={deleteRevenue} announce={announce} onDeleted={onDeleted} />
      </div>
    </article>
  );
}
