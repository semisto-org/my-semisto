import { useId } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros } from "../../api/administration";
import {
  saveSaleField,
  deleteSale,
  useSale,
  useSales,
  type SaleRecord,
  type SaleRow,
  type SaleList,
} from "../../api/administrationCounterSales";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { SaleForm } from "./SaleForm";
import {
  RecordLoading,
  Close,
  OpeningLabel,
  OpenDetail,
  Deletion,
  withIt as withBase,
  editableFields,
  day,
  link as linkClass,
  useRecordTable,
  useRecordTitle,
  type Go,
  type Cells,
  type Screen,
} from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";
import { Empty } from "../../ui/Empty";

// v2 : les Ventes du comptoir (v1 `administratio/sales`) : les ventes de
// l'exercice de la barre, les plus récentes d'abord, au tableau aux colonnes
// choisies (date, paiement et note se corrigent sur place), le total TTC en
// pied. Le tiroir (`?record=`) montre la fiche : articles, TVA par taux,
// acheteur, recettes générées ; Modifier corrige la vente, « Nouvelle vente »
// la saisit. Une vente d'un exercice clôturé est figée et le dit.

const SCREEN: Screen = {
  base: "/administration/sales",
  singulier: "vente",
  plural: "ventes",
  Name: "Vente",
  recherche: "",
  vide: "Enregistre ici les ventes du comptoir : chacune alimente les recettes et la caisse.",
};
const withIt = (params: URLSearchParams, changements: Record<string, string | null>) => withBase(SCREEN.base, params, changements);
const account = (n: number) => (n === 1 ? "1 vente" : `${n.toLocaleString("fr-BE")} ventes`);

// Pourquoi une vente ne se supprime pas (v1 `destroy`).
const REFUSAL: Record<string, string> = {
  exercice_cloture: "Cette vente est dans un exercice clôturé : elle ne se supprime plus.",
  rapprochee: "Une recette de cette vente est rapprochée d'un mouvement : défais d'abord le rapprochement, puis supprime la vente.",
};

export function Sales() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useSales(params, lens === true);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const edit = params.get("mode") === "edit";
  const t = useRecordTable({ screen: SCREEN, liste: query.data, cle: "ventes", recordKey: "vente", saveField: saveSaleField, nom: (l) => l.articles });

  return (
    <AdministrationFrame
      titre="Ventes"
      screen="sales"
      lentille={lens}
      query={query}
      subtitle={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
      actions={() => (
        <Link to={withIt(params, { record: "new", mode: null })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouvelle vente
        </Link>
      )}
    >
      {(l) => {
        const cell: Cells<SaleRow, SaleList["options"]> = { ...t.cellule, options: l.options };
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <p role="status" className="sr-only" data-testid="annonce">
              {t.annonce}
            </p>
            {l.lignes.length === 0 ? (
              <div className={`${cardClass} p-6`} data-testid="liste-vide">
                <h2 className="m-0 text-lg font-black text-encre">Aucune vente</h2>
                <p className="mb-0 mt-1 text-encre-douce">{l.aucune ? SCREEN.vide : "Aucune vente sur cet exercice."}</p>
              </div>
            ) : (
              <>
                {l.tronque && (
                  <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {l.plafond.toLocaleString("fr-BE")} ventes les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Le total porte sur tout l'exercice.
                  </p>
                )}
                <Table<SaleRow>
                  legende="Ventes"
                  colonnes={l.colonnes}
                  definitions={definitions(l, params, cell)}
                  lignes={l.lignes}
                  cle={(d) => d.id}
                  current={record}
                  labelFooter={`Total · ${account(l.total)}`}
                  onColumns={t.setColumns}
                  onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null }))}
                  ouvrir={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null })} nom={d.articles} />}
                />
              </>
            )}
            {(record !== null || fresh) && (
              <SaleDrawer
                id={record}
                modifier={edit}
                titre={l.lignes.find((d) => d.id === record)?.articles ?? null}
                go={(changements) => navigate(withIt(params, { mode: null, ...changements }), { replace: true })}
                announce={t.setAnnouncement}
                onClose={t.closeDrawer}
                onDeleted={t.deleted}
                retour={t.retour}
              />
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function definitions(list: SaleList, params: URLSearchParams, cell: Cells<SaleRow, SaleList["options"]>): Record<string, DefinitionColumn<SaleRow>> {
  const o = cell.options;
  const editable = editableFields<SaleRow>(list.colonnes.libelles, cell);
  const record = (d: SaleRow) => withIt(params, { record: String(d.id), mode: null });
  // Exercice clôturé : la vente ne se corrige plus (la raison est dite).
  const frozen = (d: SaleRow) => (d.figee ? "exercice clôturé : la vente ne se corrige plus" : null);
  return {
    date: { render: editable("date", "sold_at", (d) => <span className="tabular-nums">{day(d.date)}</span>, (d) => d.valeurs.sold_at ?? "", { type: "date" }, { figee: frozen }) },
    articles: {
      render: (d) => (
        <span className="flex min-w-0 max-w-[28rem] items-center gap-2">
          <span className="min-w-0 truncate">
            <OpeningLabel to={record(d)} nom={d.articles} />
          </span>
          {d.figee && <span className="flex-none rounded-md bg-tuile-lavande px-1.5 text-xs font-bold leading-5 text-encre-douce">Exercice clôturé</span>}
        </span>
      ),
    },
    buyer: {
      render: (d) =>
        d.buyer.url ? (
          <AppLink url={d.buyer.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.buyer.nom}
          </AppLink>
        ) : (
          <span className="text-encre-douce">{d.buyer.nom}</span>
        ),
    },
    payment_method: { render: editable("payment_method", "payment_method", (d) => d.payment_method, (d) => d.valeurs.payment_method, o && { type: "choix", options: o.paiements }, { figee: frozen }) },
    note: {
      render: editable("note", "note", (d) => d.note && <span className="block max-w-72 truncate">{d.note}</span>, (d) => d.valeurs.note, { type: "texte" }, {
        figee: (d) => frozen(d) ?? (d.note_multiligne ? "note sur plusieurs lignes : elle se corrige depuis la fiche" : null),
      }),
    },
    total: { right: true, render: (d) => <strong className="tabular-nums">{euros(d.total)}</strong>, total: euros(list.totaux.total) },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function SaleDrawer({
  id,
  modifier: edit,
  titre: title,
  go,
  announce,
  onClose,
  onDeleted,
  retour: back,
}: {
  id: number | null;
  modifier: boolean;
  titre: string | null;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const query = useSale(id);
  const titleId = useId();
  const saved = (record: SaleRecord, created: boolean) => {
    announce(created ? `Vente enregistrée : ${record.articles}, ${euros(record.total_cents)}.` : "Vente enregistrée.");
    go({ record: String(record.id) });
  };
  const form = id === null || (edit && query.data && !query.data.exercice_cloture);
  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      {form ? (
        <SaleForm
          fiche={id === null ? null : query.data!}
          titleId={titleId}
          entete={<Close onClose={onClose} />}
          onSaved={saved}
          onCancel={() => (id === null ? onClose() : go({ record: String(id) }))}
        />
      ) : query.data ? (
        <RecordView fiche={query.data} titleId={titleId} go={go} announce={announce} onClose={onClose} onDeleted={() => onDeleted(query.data!.id)} />
      ) : (
        <RecordLoading titleId={titleId} titre={title ?? "Vente"} erreur={query.isError ? "Impossible de charger cette vente." : null} onClose={onClose} />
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
  fiche: SaleRecord;
  titleId: string;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const title = useRecordTitle();
  const dt = "text-xs text-texte-discret";
  const th = "px-3 py-2 text-left text-xs font-bold text-texte-discret";
  return (
    <article className="flex flex-col" data-testid="fiche-vente">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <span>{record.paiement.libelle}</span>
          {record.acheteur.url ? (
            <AppLink url={record.acheteur.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {record.acheteur.nom}
            </AppLink>
          ) : (
            <span>{record.acheteur.nom}</span>
          )}
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.date ? `Vente du ${day(record.date)}` : "Vente"}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(record.total_cents)}</p>
        {record.exercice_cloture ? (
          <p className="m-0 mt-2 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre-douce" data-testid="exercice-cloture">
            {record.exercice_cloture}
          </p>
        ) : (
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="button" onClick={() => go({ record: String(record.id), mode: "edit" })} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
              Modifier
            </button>
          </div>
        )}
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Articles</h3>
          <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0 text-sm">
            {record.lignes.map((l) => (
              <li key={l.id} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                <span className="min-w-0 break-words">
                  {l.produit}
                  <span className="block text-xs text-encre-douce">
                    {l.quantite} × {euros(l.prix_cents)} · TVA {l.taux}
                  </span>
                </span>
                <strong className="flex-none tabular-nums">{euros(l.total_cents)}</strong>
              </li>
            ))}
          </ul>
        </section>

        {record.ventilation.length > 0 && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">TVA par taux</h3>
            <div className="overflow-x-auto rounded-xl border border-encre/7">
              <table className="min-w-full text-sm tabular-nums">
                <thead className="bg-fond-vide">
                  <tr>
                    <th scope="col" className={th}>
                      Taux
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      HTVA
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      TVA
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      TTC
                    </th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-encre/7">
                  {record.ventilation.map((v) => (
                    <tr key={v.taux}>
                      <th scope="row" className="px-3 py-2 text-left font-normal">
                        {v.taux}
                      </th>
                      <td className="px-3 py-2 text-right">{euros(v.ht_cents)}</td>
                      <td className="px-3 py-2 text-right">{euros(v.tva_cents)}</td>
                      <td className="px-3 py-2 text-right font-bold">{euros(v.ttc_cents)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </section>
        )}

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date</dt>
            <dd className="m-0 tabular-nums">{day(record.date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Moyen de paiement</dt>
            <dd className="m-0">{record.paiement.libelle}</dd>
          </div>
          <div className="col-span-2">
            <dt className={dt}>Acheteur</dt>
            <dd className="m-0">{record.acheteur.nom}</dd>
          </div>
          {record.note && (
            <div className="col-span-2">
              <dt className={dt}>Note</dt>
              <dd className="m-0 whitespace-pre-line break-words">{record.note}</dd>
            </div>
          )}
        </dl>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Recettes liées</h3>
          {record.recettes.length === 0 ? (
            <p className="m-0 text-sm text-encre-douce">Aucune recette liée à cette vente.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm">
              {record.recettes.map((r) => (
                <li key={r.id} className="flex flex-wrap items-center justify-between gap-x-3">
                  <span className="flex flex-wrap items-center gap-x-2">
                    <Link to={`/administration/revenues?record=${r.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                      {r.numero ?? "Sans numéro"}
                    </Link>
                    <span className="text-xs text-encre-douce">TVA {r.taux}</span>
                    {r.rapprochee && <span className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold text-ton-succes">Rapprochée</span>}
                  </span>
                  <span className="tabular-nums">{euros(r.total_cents)}</span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <Deletion
          screen={SCREEN}
          fiche={{ id: record.id, libelle: record.articles, suppression: record.suppression }}
          supprimer={(id) => deleteSale(id)}
          refus={REFUSAL}
          explanation="La vente quitte les comptes : ses recettes sont supprimées (le motif reste au journal), le stock est rendu et, en espèces, la caisse suit."
          announce={announce}
          onDeleted={onDeleted}
        />
      </div>
    </article>
  );
}
