import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, refusalMessage, refusalOf, type Columns } from "../../api/administration";
import {
  peppolAction,
  recordPeppol,
  usePeppolRecord,
  usePeppol,
  type CandidateExpense,
  type PeppolRecord,
  type ToProcessRow,
  type ProcessedRow,
  type PeppolList,
  type Proposal,
} from "../../api/administrationPeppol";
import { ApiError } from "../../api/client";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A11) : les factures d'achat reçues par Peppol (v1
// `administratio/peppol_invoices`). Deux vues, « À traiter » et « Traitées »,
// chacune dans le tableau d'Administratif (colonnes choisies par la personne,
// total TTC en pied) ; une facture s'ouvre dans le tiroir (`?invoice=`, un
// lien qui se partage) avec ce qu'elle dit, les dépenses proposées au
// rattachement et les gestes de la v1 : rattacher, créer la dépense, écarter,
// remettre à traiter. « Récupérer les factures Peppol » relève la boîte.
// La boîte est une file du hub : ni la structure ni l'exercice ne la filtrent.

const linkClass = `font-bold text-prune underline ${focus}`;
const accent = `${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`;
const secondaryClass = `${buttonClass} border border-encre/10 bg-white text-encre aria-disabled:opacity-60`;

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
export const day = (iso: string | null) =>
  iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(toDate(iso)) : null;

function withIt(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [key, value] of Object.entries(changements)) {
    if (value === null || value === "") p.delete(key);
    else p.set(key, value);
  }
  const q = p.toString();
  return `/administration/peppol${q ? `?${q}` : ""}`;
}

export function Peppol() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = usePeppol(params, lens === true);
  const invoice = Number(params.get("invoice")) || null;
  const [announcement, setAnnouncement] = useState("");
  // Après un geste qui sort la facture de la vue, le focus va à la rangée
  // voisine (lu par le tiroir à sa fermeture) ; undefined : l'ouvreur.
  const backAfter = useRef<number | null | undefined>(undefined);
  // « Remettre à traiter » depuis une rangée des Traitées : la rangée s'en va,
  // le focus va à sa voisine une fois la liste relue (sinon au titre).
  const discount = useRef<{ removed: number; cible: number | null } | null>(null);
  const list = query.data;
  useEffect(() => {
    const r = discount.current;
    if (!r || !list || list.lignes.some((f) => f.id === r.removed)) return;
    discount.current = null;
    rowLink(r.cible)?.focus();
  }, [list]);

  const setColumns = (c: Columns) =>
    client.setQueriesData<PeppolList>({ queryKey: ["administratif", "peppol"] }, (d) => (d ? { ...d, colonnes: c } : d));
  const closeDrawer = () => navigate(withIt(params, { invoice: null }), { replace: true });
  const reread = () => client.invalidateQueries({ queryKey: ["administratif"] });

  return (
    <AdministrationFrame
      titre="Factures Peppol"
      screen="peppol_invoices"
      lentille={lens}
      query={query}
      notFilter
      actions={() => <RecordEntry announce={setAnnouncement} apres={reread} />}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only" data-testid="annonce">
            {announcement}
          </p>
          <Tabs liste={l} />
          {l.lignes.length === 0 ? (
            <div className={`${cardClass} p-6`} data-testid="vide">
              {l.vue === "processed" ? (
                <p className="m-0 text-encre-douce">Aucune facture traitée pour l'instant.</p>
              ) : (
                <>
                  <h2 className="m-0 text-lg font-black text-encre">Rien à traiter</h2>
                  <p className="mb-0 mt-1 text-encre-douce">Les nouvelles factures d'achat arrivent ici chaque heure, ou d'un clic sur « Récupérer les factures Peppol ».</p>
                </>
              )}
            </div>
          ) : (
            <>
              {l.tronque && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.plafond.toLocaleString("fr-BE")} factures les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Le total porte sur toutes.
                </p>
              )}
              {l.vue === "processed" ? (
                <Table<ProcessedRow>
                  legende="Factures Peppol traitées"
                  colonnes={l.colonnes}
                  definitions={definitionsProcessed(l, params, setAnnouncement, reread, (id) => {
                    discount.current = id === null ? null : { removed: id, cible: neighbourRecord(l, id) };
                  })}
                  lignes={l.lignes as ProcessedRow[]}
                  cle={(f) => f.id}
                  current={invoice}
                  labelFooter={`Total (${l.total.toLocaleString("fr-BE")})`}
                  onColumns={setColumns}
                  onOpen={(f) => navigate(withIt(params, { invoice: String(f.id) }))}
                  ouvrir={(f) => <Open to={withIt(params, { invoice: String(f.id) })} nom={f.nom} />}
                />
              ) : (
                <Table<ToProcessRow>
                  legende="Factures Peppol à traiter"
                  colonnes={l.colonnes}
                  definitions={definitionsToProcess(l, params)}
                  lignes={l.lignes as ToProcessRow[]}
                  cle={(f) => f.id}
                  current={invoice}
                  labelFooter={`Total à traiter (${l.total.toLocaleString("fr-BE")})`}
                  onColumns={setColumns}
                  onOpen={(f) => navigate(withIt(params, { invoice: String(f.id) }))}
                  ouvrir={(f) => <Open to={withIt(params, { invoice: String(f.id) })} nom={f.fournisseur} />}
                />
              )}
            </>
          )}
          {invoice !== null && (
            <InvoiceDrawer
              id={invoice}
              titre={rowName(l, invoice)}
              announce={setAnnouncement}
              onClose={closeDrawer}
              apres={(result, output) => {
                setAnnouncement(result);
                void reread();
                if (output) {
                  backAfter.current = neighbourRecord(l, invoice);
                  closeDrawer();
                }
              }}
              goExpense={(url, message) => navigate(url.replace(/^\/app/, ""), { state: { annonce: message } })}
              retour={() => {
                const target = backAfter.current;
                if (target === undefined) return null;
                backAfter.current = undefined;
                return rowLink(target);
              }}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

function rowName(l: PeppolList, id: number): string | null {
  const row = l.lignes.find((f) => f.id === id);
  if (!row) return null;
  return "nom" in row ? row.nom : row.fournisseur;
}

function neighbourRecord(l: PeppolList, id: number): number | null {
  const i = l.lignes.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (l.lignes[i + 1] ?? l.lignes[i - 1])?.id ?? null;
}

function rowLink(id: number | null): HTMLElement | null {
  const el = id === null ? null : document.querySelector<HTMLElement>(`tr[data-cle="${id}"] [data-opens-drawer]`);
  return el ?? document.querySelector<HTMLElement>("main h1");
}

// ── « Récupérer les factures Peppol » ───────────────────────────────────────

function RecordEntry({ announce, apres: after }: { announce: (t: string) => void; apres: () => void }) {
  const [inProgress, setInProgress] = useState(false);
  const [error, setError] = useState("");
  const record = () => {
    if (inProgress) return;
    setInProgress(true);
    setError("");
    announce("Récupération des factures Peppol…");
    recordPeppol().then(
      (r) => {
        setInProgress(false);
        announce(r.message);
        after();
      },
      (e) => {
        setInProgress(false);
        announce("");
        const r = refusalOf(e);
        setError(r.messages.length ? r.messages.join(" ") : "La boîte Peppol n'a pas pu être relevée. Réessaie.");
      },
    );
  };
  return (
    <div className="flex flex-col items-end gap-1">
      <button type="button" onClick={record} aria-disabled={inProgress || undefined} className={accent} data-testid="relever">
        {inProgress ? "Récupération…" : "Récupérer les factures Peppol"}
      </button>
      {error && (
        <p role="alert" className="m-0 max-w-sm text-right text-sm text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

// ── Onglets ─────────────────────────────────────────────────────────────────

function Tabs({ liste: list }: { liste: PeppolList }) {
  const [params] = useSearchParams();
  const tabs = [
    { cle: "to_process", libelle: "À traiter", nombre: list.compteurs.a_traiter },
    { cle: "processed", libelle: "Traitées", nombre: list.compteurs.traitees },
  ];
  return (
    <nav aria-label="Vues des factures Peppol" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {tabs.map((o) => {
          const current = o.cle === list.vue;
          return (
            <li key={o.cle} className="flex-none">
              <Link
                to={withIt(params, { view: o.cle === "to_process" ? null : o.cle, invoice: null })}
                aria-current={current ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  current ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle} <span className={`text-xs tabular-nums ${current ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// ── Les tableaux ────────────────────────────────────────────────────────────

function Open({ to, nom: name }: { to: string; nom: string }) {
  return (
    <Link
      to={to}
      data-opens-drawer=""
      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
    >
      <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
        <rect x="3" y="3" width="18" height="18" rx="2" />
        <path d="M15 3v18" />
      </svg>
      <span className="sr-only">Ouvrir la facture « {name} »</span>
    </Link>
  );
}

const badgeClass = "rounded-full px-2 py-0.5 text-xs font-bold";

function CreditNote() {
  return <span className={`${badgeClass} ml-2 bg-tuile-ble text-ton-attention`}>Note de crédit</span>;
}

function definitionsToProcess(l: PeppolList, params: URLSearchParams): Record<string, DefinitionColumn<ToProcessRow>> {
  return {
    date: { render: (f) => day(f.date) },
    fournisseur: {
      render: (f) => (
        <>
          <Link to={withIt(params, { invoice: String(f.id) })} className={`inline-flex min-h-11 items-center ${linkClass}`}>
            {f.fournisseur}
          </Link>
          {f.note_de_credit && <CreditNote />}
        </>
      ),
    },
    tva: { render: (f) => f.tva },
    numero: { render: (f) => f.numero },
    objet: { render: (f) => f.objet },
    paiement: {
      render: (f) => <span className={`${badgeClass} ${f.paiement.payee ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>{f.paiement.libelle}</span>,
    },
    pdf: { render: (f) => (f.pdf ? "Oui" : "Sans PDF") },
    ttc: { right: true, render: (f) => euros(f.ttc_cents), total: euros(l.totaux.ttc_cents) },
  };
}

function definitionsProcessed(
  l: PeppolList,
  params: URLSearchParams,
  announce: (t: string) => void,
  reread: () => void,
  noteDiscount: (id: number | null) => void,
): Record<string, DefinitionColumn<ProcessedRow>> {
  return {
    date: { render: (f) => day(f.date) },
    nom: {
      render: (f) => (
        <>
          <Link to={withIt(params, { invoice: String(f.id) })} className={`inline-flex min-h-11 items-center ${linkClass}`}>
            {f.nom}
          </Link>
          {f.note_de_credit && <CreditNote />}
        </>
      ),
    },
    statut: { render: (f) => f.statut.libelle },
    par: { render: (f) => f.par },
    traitee_le: { render: (f) => day(f.traitee_le) },
    depense: {
      render: (f) =>
        f.depense ? (
          <AppLink url={f.depense.url} className={`inline-flex min-h-11 items-center ${linkClass}`}>
            Voir la dépense
            <span className="sr-only"> « {f.depense.nom} »</span>
          </AppLink>
        ) : f.remettre ? (
          <Restore id={f.id} nom={f.nom} announce={announce} note={noteDiscount} apres={reread} />
        ) : null,
    },
    ttc: { right: true, render: (f) => euros(f.ttc_cents), total: euros(l.totaux.ttc_cents) },
  };
}

// « Remettre à traiter », depuis la rangée d'une facture écartée.
function Restore({
  id,
  nom: name,
  announce,
  note,
  apres: after,
}: {
  id: number;
  nom: string;
  announce: (t: string) => void;
  note: (id: number | null) => void;
  apres: () => void;
}) {
  const [inProgress, setInProgress] = useState(false);
  return (
    <button
      type="button"
      aria-disabled={inProgress || undefined}
      aria-label={`Remettre à traiter « ${name} »`}
      onClick={() => {
        if (inProgress) return;
        setInProgress(true);
        note(id);
        peppolAction(id, "restore").then(
          (r) => {
            announce(`${r.message} « ${name} »`);
            after();
          },
          (e) => {
            note(null);
            setInProgress(false);
            announce(refusalMessage(refusalOf(e)));
          },
        );
      }}
      className={`inline-flex min-h-11 items-center ${linkClass}`}
    >
      Remettre à traiter
    </button>
  );
}

// ── Le tiroir ───────────────────────────────────────────────────────────────

function InvoiceDrawer({
  id,
  titre: title,
  announce,
  onClose,
  apres: after,
  goExpense,
  retour: back,
}: {
  id: number;
  titre: string | null;
  announce: (t: string) => void;
  onClose: () => void;
  // Le message du geste ; `sortie` : la facture quitte la vue (fermer le tiroir).
  apres: (message: string, output: boolean) => void;
  goExpense: (url: string, message: string) => void;
  retour: () => HTMLElement | null;
}) {
  const [q, setQ] = useState("");
  const query = usePeppolRecord(id, q);
  const titleId = useId();
  const notFound = query.error instanceof ApiError && query.error.status === 404;
  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={back}>
      {query.data && !notFound ? (
        <RecordView fiche={query.data} titleId={titleId} q={q} search={setQ} announce={announce} onClose={onClose} apres={after} goExpense={goExpense} />
      ) : (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Close onClose={onClose} />
          </div>
          <h2 id={titleId} className="m-0 text-lg font-black text-encre">
            {title ?? "Facture Peppol"}
          </h2>
          {query.isError ? (
            <p role="alert" className="m-0">
              {notFound ? "Cette facture n'existe pas dans ce hub." : "Impossible de charger cette facture."}
            </p>
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement…
            </p>
          )}
        </div>
      )}
    </SideDrawer>
  );
}

function Close({ onClose }: { onClose: () => void }) {
  return (
    <button type="button" onClick={onClose} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

type Action = "create" | "attach" | "dismiss" | "restore";

function RecordView({
  fiche: record,
  titleId,
  q,
  search,
  announce,
  onClose,
  apres: after,
  goExpense,
}: {
  fiche: PeppolRecord;
  titleId: string;
  q: string;
  search: (q: string) => void;
  announce: (t: string) => void;
  onClose: () => void;
  apres: (message: string, output: boolean) => void;
  goExpense: (url: string, message: string) => void;
}) {
  const client = useQueryClient();
  const title = useRef<HTMLHeadingElement>(null);
  const [inProgress, setInProgress] = useState<string | null>(null);
  const [error, setError] = useState("");
  const alert = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  // Un geste à la fois ; un refus s'affiche dans le tiroir et y prend le focus.
  const act = (action: Action, key: string, body: Record<string, unknown> = {}) => {
    if (inProgress) return;
    setInProgress(key);
    setError("");
    peppolAction(record.id, action, body).then(
      (r) => {
        setInProgress(null);
        client.setQueriesData<PeppolRecord>({ queryKey: ["administratif", "peppol-fiche", record.id] }, () => r.facture);
        if (action === "create" && r.depense) {
          // Comme la v1 : la fiche de la dépense, à compléter (pôle, catégorie).
          announce(r.message);
          void client.invalidateQueries({ queryKey: ["administratif"] });
          goExpense(`${r.depense.url}&mode=edit`, r.message);
          return;
        }
        if (action === "restore") {
          after(r.message, false);
          title.current?.focus();
          return;
        }
        after(r.message, true);
      },
      (e) => {
        setInProgress(null);
        setError(refusalMessage(refusalOf(e), "Le geste n'a pas abouti. Réessaie."));
      },
    );
  };

  const waiting = record.statut.cle === "pending";
  const meta = [day(record.date), record.numero && `n° ${record.numero}`, record.communication && `communication ${record.communication}`].filter(Boolean).join(" · ");
  return (
    <article className="flex flex-col" data-testid="fiche-peppol">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {meta && <span className="tabular-nums">{meta}</span>}
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.fournisseur.nom ?? record.nom}
        </h2>
        {record.objet && <p className="m-0 mt-0.5 text-sm text-encre-douce">{record.objet}</p>}
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(record.ttc_cents)}</p>
        <div className="mt-2 flex flex-wrap gap-1.5">
          <span className={`${badgeClass} bg-tuile-lavande text-encre`} data-testid="statut">
            {record.statut.libelle}
          </span>
          {record.recue && <span className={`${badgeClass} bg-tuile-lavande text-prune`}>{record.recue}</span>}
          {record.note_de_credit && <span className={`${badgeClass} bg-tuile-ble text-ton-attention`}>Note de crédit</span>}
          <span className={`${badgeClass} ${record.paiement.payee ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>{record.paiement.libelle}</span>
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {error && (
          <p ref={alert} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none">
            {error}
          </p>
        )}

        <dl className="m-0 grid gap-x-6 gap-y-3 rounded-xl border border-encre/7 bg-fond-vide/60 px-4 py-3.5 text-sm sm:grid-cols-2" data-testid="facture">
          <div className="min-w-0">
            <dt className="text-xs font-bold text-texte-discret">Fournisseur</dt>
            <dd className="m-0 mt-0.5 text-encre">
              <span className="font-semibold">{record.fournisseur.nom ?? "Inconnu"}</span>
              {record.fournisseur.tva && <span className="block text-xs tabular-nums text-encre-douce">TVA {record.fournisseur.tva}</span>}
              {record.fournisseur.email && <span className="block break-all text-xs text-encre-douce">{record.fournisseur.email}</span>}
            </dd>
          </div>
          <div className="min-w-0">
            <dt className="text-xs font-bold text-texte-discret">TVA selon la facture</dt>
            <dd className="m-0 mt-0.5">
              {record.groupes_tva.length > 0 ? (
                <table className="w-full text-xs tabular-nums text-encre" data-testid="groupes-tva">
                  <thead className="text-texte-discret">
                    <tr>
                      <th scope="col" className="py-0.5 text-left font-medium">
                        Taux
                      </th>
                      <th scope="col" className="py-0.5 text-right font-medium">
                        HT
                      </th>
                      <th scope="col" className="py-0.5 text-right font-medium">
                        TVA
                      </th>
                    </tr>
                  </thead>
                  <tbody>
                    {record.groupes_tva.map((g, i) => (
                      <tr key={i}>
                        <td className="py-0.5">{g.taux}</td>
                        <td className="py-0.5 text-right">{euros(g.ht_cents)}</td>
                        <td className="py-0.5 text-right">{euros(g.tva_cents)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              ) : (
                <span className="text-xs tabular-nums text-encre">
                  HT {euros(record.ht_cents)} · TVA {euros(record.tva_cents)}
                </span>
              )}
            </dd>
          </div>
        </dl>

        {waiting ? (
          <>
            <section aria-labelledby={`${titleId}-rattacher`} className="flex flex-col gap-2.5" data-testid="propositions">
              <h3 id={`${titleId}-rattacher`} className="m-0 text-sm font-black text-encre">
                La dépense est déjà en compta
              </h3>
              <p className="m-0 text-xs text-encre-douce">
                La facture devient le justificatif de la dépense choisie. Au même montant TTC, la dépense prend aussi la TVA et le fournisseur de la facture.
              </p>
              {record.propositions && record.propositions.length > 0 ? (
                <ul className="m-0 flex list-none flex-col gap-2 p-0">
                  {record.propositions.map((p) => (
                    <li key={p.id}>
                      <Candidate depense={p} proposal={p} inProgress={inProgress} rattacher={() => act("attach", `rattacher-${p.id}`, { expense_id: p.id })} />
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="m-0 text-sm text-encre-douce">Aucune dépense sans facture au même montant, ni chez ce fournisseur.</p>
              )}
              <Search
                q={q}
                search={search}
                resultats={record.recherche?.q ? record.recherche.resultats : null}
                inProgress={inProgress}
                rattacher={(d) => act("attach", `rattacher-${d.id}`, { expense_id: d.id })}
              />
            </section>

            <section aria-labelledby={`${titleId}-creer`} className="flex flex-col gap-2 rounded-xl border border-dashed border-encre/10 px-4 py-3.5">
              <h3 id={`${titleId}-creer`} className="m-0 text-sm font-black text-encre">
                C'est une nouvelle dépense
              </h3>
              <p className="m-0 text-xs text-encre-douce">
                La dépense est créée aux montants et aux taux de la facture, au nom du fournisseur (créé s'il n'existe pas), avec la facture en justificatif. Tu complètes ensuite le
                pôle et la catégorie.
              </p>
              {record.verrou_creation && (
                <p id={`${titleId}-verrou`} className="m-0 text-xs font-bold text-ton-attention">
                  {record.verrou_creation}
                </p>
              )}
              <div>
                <button
                  type="button"
                  onClick={() => !record.verrou_creation && act("create", "create")}
                  aria-disabled={Boolean(record.verrou_creation) || inProgress !== null || undefined}
                  aria-describedby={record.verrou_creation ? `${titleId}-verrou` : undefined}
                  className={secondaryClass}
                >
                  {inProgress === "create" ? "Création…" : "Créer la dépense"}
                </button>
              </div>
            </section>

            <div className="flex flex-wrap items-center gap-x-3 text-sm text-encre-douce">
              <span>Déjà en compta autrement ?</span>
              <button type="button" onClick={() => act("dismiss", "dismiss")} aria-disabled={inProgress !== null || undefined} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                {inProgress === "dismiss" ? "Mise à l'écart…" : "Écarter cette facture"}
              </button>
            </div>
          </>
        ) : (
          <section aria-labelledby={`${titleId}-traitement`} className="flex flex-col gap-2" data-testid="traitement">
            <h3 id={`${titleId}-traitement`} className="m-0 text-sm font-black text-encre">
              Traitement
            </h3>
            <p className="m-0 text-sm text-encre">
              {[record.statut.libelle, record.traitement?.par && `par ${record.traitement.par}`, record.traitement?.le && `le ${day(record.traitement.le)}`].filter(Boolean).join(" ")}
            </p>
            {record.traitement?.depense && (
              <AppLink url={record.traitement.depense.url} className={`inline-flex min-h-11 items-center text-sm ${linkClass}`}>
                Voir la dépense « {record.traitement.depense.nom} »
              </AppLink>
            )}
            {record.gestes.remettre && (
              <div>
                <button type="button" onClick={() => act("restore", "restore")} aria-disabled={inProgress !== null || undefined} className={secondaryClass}>
                  {inProgress === "restore" ? "Remise…" : "Remettre à traiter"}
                </button>
              </div>
            )}
          </section>
        )}

        <section aria-labelledby={`${titleId}-pdf`} className="flex flex-col gap-2">
          <h3 id={`${titleId}-pdf`} className="m-0 text-sm font-black text-encre">
            La facture
          </h3>
          {record.pdf ? (
            <>
              <a href={record.pdf.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 min-w-0 items-center break-all text-sm ${linkClass}`}>
                Ouvrir {record.pdf.nom}
                <span className="sr-only"> (nouvel onglet)</span>
              </a>
              <iframe src={record.pdf.url} title={`Facture ${record.pdf.nom}`} className="hidden h-[60vh] w-full rounded-xl border border-encre/7 bg-fond-vide sm:block" />
            </>
          ) : (
            <p className="m-0 text-sm text-encre-douce">Le PDF de cette facture n'a pas été fourni.</p>
          )}
        </section>
      </div>
    </article>
  );
}

// Une dépense proposée (notée) ou trouvée par la recherche.
function Candidate({
  depense: d,
  proposal: p,
  inProgress,
  rattacher: attach,
}: {
  depense: CandidateExpense;
  proposal?: Proposal;
  inProgress: string | null;
  rattacher: () => void;
}) {
  const id = useId();
  const gap = d.ecart_cents !== 0 ? `écart ${d.ecart_cents > 0 ? "+" : "−"}${euros(Math.abs(d.ecart_cents))}` : null;
  const details = [d.date && `${day(d.date)}${d.ecart ? ` (${d.ecart})` : ""}`, d.fournisseur, d.reference, d.statut.libelle].filter(Boolean).join(" · ");
  return (
    <div
      className={`flex flex-wrap items-center gap-x-4 gap-y-2 rounded-xl bg-white px-4 py-3 ${p?.meilleure ? "border-2 border-prune" : "border border-encre/10"}`}
      data-testid={p ? "proposition" : "resultat"}
    >
      <div className="flex min-w-0 flex-[1_1_14rem] flex-col gap-1">
        <AppLink url={d.url} className={`inline-flex min-h-11 min-w-0 items-center break-words text-sm ${linkClass}`}>
          {d.nom}
        </AppLink>
        <span className="text-xs text-encre-douce">{details}</span>
        {p && (p.raisons.length > 0 || p.alertes.length > 0) && (
          <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
            {p.raisons.map((r) => (
              <li key={r} className={`${badgeClass} bg-tuile-pousse text-ton-succes`}>
                {r}
              </li>
            ))}
            {p.alertes.map((a) => (
              <li key={a} className={`${badgeClass} bg-tuile-ble text-ton-attention`}>
                Attention : {a}
              </li>
            ))}
          </ul>
        )}
        {d.verrou && (
          <p id={`${id}-verrou`} className="m-0 text-xs font-bold text-ton-attention">
            {d.verrou}
          </p>
        )}
      </div>
      <div className="flex flex-col items-end">
        <span className="text-base font-black tabular-nums text-encre">{euros(d.ttc_cents)}</span>
        {gap && <span className="text-xs font-bold text-ton-attention">{gap}</span>}
        {p && <span className="text-xs font-bold text-encre-douce">{p.niveau.libelle}</span>}
      </div>
      <button
        type="button"
        onClick={() => !d.verrou && attach()}
        aria-disabled={Boolean(d.verrou) || inProgress !== null || undefined}
        aria-label={`Rattacher la facture à « ${d.nom} »`}
        aria-describedby={d.verrou ? `${id}-verrou` : undefined}
        className={p?.meilleure ? accent : secondaryClass}
      >
        {inProgress === `rattacher-${d.id}` ? "Rattachement…" : "Rattacher"}
      </button>
    </div>
  );
}

function Search({
  q,
  search,
  resultats: results,
  inProgress,
  rattacher: attach,
}: {
  q: string;
  search: (q: string) => void;
  resultats: CandidateExpense[] | null;
  inProgress: string | null;
  rattacher: (d: CandidateExpense) => void;
}) {
  const [text, setText] = useState(q);
  const send = (e: FormEvent) => {
    e.preventDefault();
    search(text.trim());
  };
  let content: ReactNode = null;
  if (results)
    content =
      results.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Dépenses trouvées">
          {results.map((d) => (
            <li key={d.id}>
              <Candidate depense={d} inProgress={inProgress} rattacher={() => attach(d)} />
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-sm text-encre-douce">Aucune dépense ne correspond.</p>
      );
  return (
    <div className="flex flex-col gap-2">
      <form role="search" aria-label="Chercher une autre dépense" onSubmit={send} className="flex flex-wrap items-end gap-2">
        <label className="flex min-w-0 flex-[1_1_12rem] flex-col gap-1 text-xs font-bold text-texte-discret">
          Chercher une autre dépense
          <input
            type="search"
            value={text}
            onChange={(e) => setText(e.target.value)}
            placeholder="Nom, fournisseur, référence ou montant"
            className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
          />
        </label>
        <button type="submit" className={secondaryClass}>
          Chercher
        </button>
      </form>
      <p role="status" className="sr-only">
        {results ? (results.length === 1 ? "1 dépense trouvée." : `${results.length} dépenses trouvées.`) : ""}
      </p>
      {content}
    </div>
  );
}
