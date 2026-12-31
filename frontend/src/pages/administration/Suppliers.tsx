import { useEffect, useId, useRef, useState, type FormEvent, type MutableRefObject, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  euros,
  refusalMessage,
  editSupplier,
  refusalOf,
  useSupplier,
  useSuppliers,
  type ContactField,
  type Columns,
  type SupplierRecord,
  type TransactionSupplier,
  type PartSupplier,
  type SupplierRow,
  type SupplierList,
} from "../../api/administration";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { EditableCell, type Value } from "./EditableCell";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 : le répertoire des Fournisseurs d'Administratif (v1
// `administratio/suppliers`, dont la liste et la page d'un fournisseur redirigent ici ;
// `?record=` de la v1 devient `?contact=`). Une ligne par contrepartie (un contact du hub,
// ou un nom tapé sur des dépenses), les filtres de la v1 (recherche, rôles,
// tri ; mêmes paramètres d'adresse), le tableau aux colonnes choisies par la
// personne avec ses totaux sur tout le filtre, et la fiche dans le tiroir
// (`?contact=` ou `?name=`, un lien qui se partage). La modification d'un
// fournisseur s'ouvre dans le tiroir, sa fiche de contact dans l'annuaire React.

const linkClass = `font-bold text-prune underline ${focus}`;

const ROLES: Record<string, string> = {
  supplier: "bg-encre/7 text-encre-douce",
  client: "bg-tuile-pousse text-ton-succes",
  both: "bg-tuile-lavande text-prune",
};

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const day = (iso: string | null) => (iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(toDate(iso)) : null);
// Les Semos sont en centi-Semos : « 5 », « 0,5 », « −5 » (vrai signe moins), comme la v1.
const semos = (centi: number) => {
  const n = new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 2 }).format(Math.abs(centi) / 100);
  return `${centi < 0 ? "−" : ""}${n} Semos`;
};

function withIt(params: URLSearchParams, changes: Record<string, string | string[] | null>) {
  const p = new URLSearchParams(params);
  for (const [key, value] of Object.entries(changes)) {
    p.delete(key);
    if (Array.isArray(value)) value.forEach((v) => p.append(key, v));
    else if (value !== null && value !== "") p.set(key, value);
  }
  const q = p.toString();
  return `/administration/suppliers${q ? `?${q}` : ""}`;
}

// Ce qui ouvre la rangée dans le tiroir : le contact, sinon le nom tapé.
const opening = (l: SupplierRow) => (l.contact_id !== null ? { contact: String(l.contact_id), name: null } : { contact: null, name: l.name });

export function Suppliers() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = useSuppliers(params, lens === true);
  const contact = Number(params.get("contact")) || null;
  const name = contact === null ? params.get("name")?.trim() || null : null;
  const open = contact !== null || name !== null;
  // « Réinitialiser les filtres » se retire de la page : le focus va ensuite à la recherche.
  const wasReset = useRef(false);
  const [announcement, setAnnouncement] = useState("");
  // La cellule ouverte (n° de TVA ou e-mail d'un contact), comme la v1.
  const [editing, setEditing] = useState<{ contact: number; champ: string } | null>(null);
  // Après une écriture, la liste et la fiche se relisent.
  const reread = () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["administratif", "fournisseurs"] }),
      client.invalidateQueries({ queryKey: ["administratif", "fournisseur"] }),
    ]);
  const cell: Cells = {
    edition: editing,
    ouvrir: (contactId, field) => setEditing({ contact: contactId, champ: field }),
    close: () => setEditing(null),
    enregistrer: async (contactId, rowName, field, column, value) => {
      setAnnouncement("");
      await editSupplier(contactId, { [field]: String(value) });
      await reread();
      setAnnouncement(`Modification enregistrée (${column.toLowerCase()}) pour « ${rowName} ».`);
    },
  };

  const setColumns = (c: Columns) =>
    client.setQueriesData<SupplierList>({ queryKey: ["administratif", "fournisseurs"] }, (d) => (d ? { ...d, colonnes: c } : d));

  return (
    <AdministrationFrame
      titre="Fournisseurs"
      screen="suppliers"
      lentille={lens}
      query={query}
      subtitle={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
    >
      {(l) => {
        // Le tableau repère ses rangées par un nombre : leur place dans la liste.
        const seats = new Map(l.lignes.map((f, i) => [f, i]));
        const current = open ? l.lignes.findIndex((f) => (contact !== null ? f.contact_id === contact : f.contact_id === null && f.name === name)) : -1;
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <p role="status" className="sr-only" data-testid="annonce">
              {announcement}
            </p>
            <Filters liste={l} reset={wasReset} />
            {l.lignes.length === 0 ? (
              <EmptyState liste={l} reset={wasReset} />
            ) : (
              <>
                {l.truncated && (
                  <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {l.plafond.toLocaleString("fr-BE")} premiers fournisseurs sont affichés, sur {l.total.toLocaleString("fr-BE")}. Affine la recherche pour voir les autres. Les totaux portent sur tout le filtre.
                  </p>
                )}
                <Table<SupplierRow>
                  legende="Fournisseurs"
                  colonnes={l.colonnes}
                  definitions={definitions(l, params, cell)}
                  lignes={l.lignes}
                  cle={(f) => seats.get(f) ?? -1}
                  current={current >= 0 ? current : null}
                  labelFooter={`Total · ${l.total === 1 ? "1 fournisseur" : `${l.total.toLocaleString("fr-BE")} fournisseurs`}`}
                  onColumns={setColumns}
                  onOpen={(f) => navigate(withIt(params, opening(f)))}
                />
              </>
            )}
            {open && (
              <SupplierDrawer
                choix={{ contact, nom: name }}
                titre={current >= 0 ? (l.lignes[current]?.name ?? null) : name}
                onClose={() => navigate(withIt(params, { contact: null, name: null }), { replace: true })}
                announce={setAnnouncement}
                reread={reread}
              />
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

// ── Filtres ──────────────────────────────────────────────────────────────────

// Comme les dépenses, le formulaire s'applique au bouton « Filtrer » : rien
// ne part en cochant un rôle ou en changeant le tri.
function Filters({ liste: list, reset: wasReset }: { liste: SupplierList; reset: MutableRefObject<boolean> }) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const location = useLocation();
  const id = useId();
  const search = useRef<HTMLInputElement>(null);
  const f = list.filtres;
  // Le formulaire suit l'ADRESSE, pas la liste : pendant la relecture, la liste
  // affichée est encore l'ancienne, et ses filtres avec.
  const initial = () => ({ q: params.get("q") ?? "", roles: params.getAll("roles[]"), tri: params.get("sort") ?? "", direction: params.get("direction") === "asc" ? "asc" : "desc" });
  const [v, setV] = useState(initial);
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps
  // Après « Réinitialiser les filtres » (le lien disparaît), le focus revient
  // à la recherche, sinon au titre de l'écran : jamais laissé sur la page.
  useEffect(() => {
    if (!wasReset.current || f.actifs) return;
    wasReset.current = false;
    (search.current ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [f.actifs, wasReset]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    navigate(withIt(params, { q: v.q, "roles[]": v.roles, sort: v.tri, direction: v.tri ? v.direction : null, contact: null, name: null }));
  };
  const toggle = (r: string) => setV({ ...v, roles: v.roles.includes(r) ? v.roles.filter((x) => x !== r) : [...v.roles, r] });
  const field = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
  const label = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
  const reset = withIt(params, { q: null, "roles[]": null, contact: null, name: null });

  return (
    <form role="search" aria-label="Filtrer les fournisseurs" onSubmit={send} className={`${cardClass} grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-[2fr_2fr_1fr_1fr]`}>
      <label className={label}>
        Recherche
        <input ref={search} type="search" name="q" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder="Nom du fournisseur ou du client" className={field} />
      </label>
      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
        <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Rôles</legend>
        <div className="flex flex-wrap gap-x-4">
          {f.options.roles.map((o) => (
            <label key={o.cle} className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-encre">
              <input type="checkbox" checked={v.roles.includes(o.cle)} onChange={() => toggle(o.cle)} className={`size-4 ${focus}`} />
              {o.libelle}
            </label>
          ))}
        </div>
      </fieldset>
      <label className={label} htmlFor={`${id}-tri`}>
        Trier par
        <select id={`${id}-tri`} value={v.tri} onChange={(e) => setV({ ...v, tri: e.target.value })} className={field}>
          <option value="">Le plus lourd d'abord</option>
          {f.options.sorts.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      <label className={label}>
        Sens
        <select value={v.direction} disabled={!v.tri} onChange={(e) => setV({ ...v, direction: e.target.value as "asc" | "desc" })} className={`${field} disabled:opacity-50`}>
          <option value="desc">Décroissant</option>
          <option value="asc">Croissant</option>
        </select>
      </label>
      <div className="flex flex-wrap items-end gap-2 sm:col-span-2 xl:col-span-4">
        <button type="submit" className={`${buttonClass} bg-encre text-white`}>
          Filtrer
        </button>
        {f.actifs && (
          <Link to={reset} onClick={() => (wasReset.current = true)} className={`inline-flex min-h-11 items-center px-2 text-sm ${linkClass}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
    </form>
  );
}

function EmptyState({ liste: list, reset: wasReset }: { liste: SupplierList; reset: MutableRefObject<boolean> }) {
  const [params] = useSearchParams();
  const f = list.filtres;
  return (
    <div className={`${cardClass} p-6`} data-testid="liste-vide">
      {list.aucun ? (
        <>
          <h2 className="m-0 text-xl font-black text-encre">Aucun fournisseur</h2>
          <p className="mb-0 mt-2 text-encre-douce">Les fournisseurs et les clients apparaissent ici dès qu'une dépense ou une recette les cite.</p>
        </>
      ) : (
        <>
          <p className="m-0 text-encre-douce">
            {f.actifs ? "Aucun fournisseur ne correspond à ces filtres." : list.contexte.exercice ? `Aucune pièce sur l'exercice ${list.contexte.exercice}.` : "Aucun fournisseur."}
          </p>
          {f.actifs && (
            <Link to={withIt(params, { q: null, "roles[]": null })} onClick={() => (wasReset.current = true)} className={`mt-2 inline-flex min-h-11 items-center ${linkClass}`}>
              Réinitialiser les filtres
            </Link>
          )}
        </>
      )}
    </div>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

type Cells = {
  edition: { contact: number; champ: string } | null;
  ouvrir: (contact: number, field: string) => void;
  close: () => void;
  enregistrer: (contact: number, name: string, field: string, column: string, value: Value) => Promise<unknown>;
};

function definitions(list: SupplierList, params: URLSearchParams, cell: Cells): Record<string, DefinitionColumn<SupplierRow>> {
  const t = list.totaux;
  // Le n° de TVA et l'e-mail d'un contact se corrigent sur place, comme en v1 ;
  // un nom tapé n'a pas de fiche de facturation.
  const editable = (field: "vat_number" | "email", display: (f: SupplierRow) => ReactNode) => (f: SupplierRow) => {
    if (f.contact_id === null) return display(f);
    const contactId = f.contact_id;
    const column = list.colonnes.labels[field] ?? field;
    return (
      <EditableCell
        colonne={column}
        display={display(f)}
        valeur={f[field] ?? ""}
        editor={{ type: "texte" }}
        ouvert={cell.edition?.contact === contactId && cell.edition.champ === field}
        onOpen={() => cell.ouvrir(contactId, field)}
        onClose={cell.close}
        onSave={(v) => cell.enregistrer(contactId, f.name, field, column, v)}
      />
    );
  };
  return {
    name: {
      render: (f) => (
        <Link
          to={withIt(params, opening(f))}
          data-opens-drawer=""
          className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-prune ${focus}`}
        >
          {f.name}
        </Link>
      ),
    },
    role: { render: (f) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${ROLES[f.role.cle] ?? ROLES.supplier}`}>{f.role.libelle}</span> },
    pieces: { right: true, render: (f) => String(f.pieces) },
    depenses: { right: true, render: (f) => (f.expenses_count ? euros(f.depenses) : null), total: euros(t.depenses) },
    recettes: { right: true, render: (f) => (f.revenues_count ? euros(f.recettes) : null), total: euros(t.recettes) },
    a_payer: {
      right: true,
      render: (f) => (f.a_payer ? <span className="font-bold text-ton-erreur">{euros(f.a_payer)}</span> : null),
      total: euros(t.a_payer),
    },
    derniere: { render: (f) => day(f.derniere) },
    membre: {
      render: (f) =>
        f.membre ? (
          f.membre.etat === "en_ordre" ? (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">
              Oui<span className="sr-only"> (jusqu'au {day(f.membre.until_date)})</span>
            </span>
          ) : (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Échue</span>
          )
        ) : null,
    },
    semos: { right: true, render: (f) => (f.semos === null ? null : <span className={f.semos < 0 ? "text-ton-erreur" : ""}>{semos(f.semos)}</span>) },
    vat_number: { render: editable("vat_number", (f) => f.vat_number && <span className="font-mono text-xs">{f.vat_number}</span>) },
    email: { render: editable("email", (f) => f.email) },
    city: { render: (f) => f.city },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function SupplierDrawer({
  choix: choice,
  titre: title,
  onClose,
  announce,
  reread,
}: {
  choix: { contact: number | null; nom: string | null };
  titre: string | null;
  onClose: () => void;
  announce: (text: string) => void;
  reread: () => Promise<unknown>;
}) {
  const [params] = useSearchParams();
  const query = useSupplier(choice, params);
  const titleId = useId();
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      {query.data ? (
        <RecordView fiche={query.data} titleId={titleId} onClose={onClose} announce={announce} reread={reread} />
      ) : (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Close onClose={onClose} />
          </div>
          <h2 id={titleId} className="m-0 text-lg font-black text-encre">
            {title ?? "Fournisseur"}
          </h2>
          {query.isError ? (
            <p role="alert" className="m-0">
              Impossible de charger ce fournisseur.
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

function RecordView({
  fiche: record,
  titleId,
  onClose,
  announce,
  reread,
}: {
  fiche: SupplierRecord;
  titleId: string;
  onClose: () => void;
  announce: (text: string) => void;
  reread: () => Promise<unknown>;
}) {
  const [edit, setEdit] = useState(false);
  // Le formulaire refermé rend le focus : au bouton « Modifier » (Annuler),
  // au titre de la fiche (enregistré). Après le rendu, jamais sur la page.
  const [back, setBack] = useState<"bouton" | "titre" | null>(null);
  const editButton = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (edit || !back) return;
    const target = back === "bouton" && editButton.current?.isConnected ? editButton.current : document.getElementById(titleId);
    target?.focus();
    setBack(null);
  }, [edit, back, titleId]);
  const c = record.chiffres;
  const dt = "text-xs text-texte-discret";
  const dd = "m-0 font-bold tabular-nums text-encre";
  const several = (n: number, a: string, des: string) => (n === 1 ? `1 ${a}` : `${n} ${des}`);
  return (
    <article className="flex flex-col" data-testid="fiche-fournisseur">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <span className={`rounded-full px-2 py-0.5 font-bold ${ROLES[record.role.cle] ?? ROLES.supplier}`}>{record.role.libelle}</span>
          {record.contact_id === null && <span>Nom tapé sur des pièces</span>}
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.nom}
        </h2>
        {record.first_record && (
          <p className="m-0 mt-0.5 text-xs text-encre-douce">
            Pièces du {day(record.first_record)} au {day(record.last_record)}
          </p>
        )}
        <NavPeriod annees={record.annees} recordYear={record.by_period.annee} />
        <div className="mt-3 flex flex-wrap gap-2">
          {record.contact && record.contact_id !== null && (
            <button
              ref={editButton}
              type="button"
              aria-expanded={edit}
              onClick={() => setEdit(!edit)}
              className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}
            >
              Modifier
            </button>
          )}
          {record.liens.page && (
            <AppLink url={record.liens.page} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
              Fiche du contact
            </AppLink>
          )}
        </div>
      </header>
      {edit && record.contact && record.contact_id !== null && (
        <div className="px-6 pt-5">
          <InvoicingForm
            id={record.contact_id}
            contact={record.contact}
            onCancel={() => {
              setEdit(false);
              setBack("bouton");
            }}
            onRefusal={() => announce("")}
            onSaved={async () => {
              await reread();
              setEdit(false);
              setBack("titre");
              announce("Fiche de facturation enregistrée.");
            }}
          />
        </div>
      )}

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Sur la période</h3>
          <dl className="m-0 grid grid-cols-2 gap-3">
            <div className="rounded-xl border border-encre/7 p-3">
              <dt className={dt}>Dépenses TTC · {several(c.expenses_count, "pièce", "pièces")}</dt>
              <dd className={dd}>{euros(c.expenses_incl_vat)}</dd>
              <dd className="m-0 text-xs text-encre-douce" data-testid="fournisseur-dont-tva">dont {euros(c.expenses_incl_vat - c.depenses_ht)} de TVA</dd>
            </div>
            <div className="rounded-xl border border-encre/7 p-3">
              <dt className={dt}>Recettes TTC · {several(c.revenues_count, "pièce", "pièces")}</dt>
              <dd className={dd}>{euros(c.revenues_incl_vat)}</dd>
              <dd className="m-0 text-xs text-encre-douce" data-testid="fournisseur-recettes-htva">{euros(c.recettes_ht)} HTVA</dd>
            </div>
          </dl>
        </section>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Aujourd'hui</h3>
          <dl className="m-0 grid grid-cols-2 gap-3">
            <div className="rounded-xl border border-encre/7 p-3">
              <dt className={dt}>Reste à payer</dt>
              <dd className={`${dd} ${c.a_payer ? "text-ton-erreur" : ""}`}>
                {c.to_pay_count > 0 ? (
                  <AppLink url={record.liens.a_payer} className={`inline-flex min-h-11 flex-col justify-center no-underline ${focus}`}>
                    <span>{euros(c.a_payer)}</span>
                    <span className="text-xs font-bold underline">{several(c.to_pay_count, "facture à payer", "factures à payer")}</span>
                  </AppLink>
                ) : (
                  euros(c.a_payer)
                )}
              </dd>
            </div>
            <div className="rounded-xl border border-encre/7 p-3">
              <dt className={dt}>Reste à encaisser</dt>
              <dd className={dd}>{euros(c.to_collect)}</dd>
            </div>
          </dl>
          {c.sans_justificatif > 0 && (
            <p className="m-0 mt-2 text-sm font-bold">
              <AppLink url={record.liens.sans_justificatif} className={`inline-flex min-h-11 items-center text-ton-erreur underline ${focus}`}>
                {several(c.sans_justificatif, "dépense sans justificatif", "dépenses sans justificatif")}.
              </AppLink>
            </p>
          )}
        </section>

        {record.billing && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">Facturation</h3>
            <dl className="m-0 grid gap-2 text-sm">
              <div>
                <dt className={dt}>N° de TVA</dt>
                <dd className="m-0 font-mono">{record.billing.vat_number ?? <span className="font-sans text-texte-discret">Non renseigné</span>}</dd>
              </div>
              <div>
                <dt className={dt}>E-mail</dt>
                <dd className="m-0 break-words">{record.billing.email ?? <span className="text-texte-discret">Non renseigné</span>}</dd>
              </div>
              <div>
                <dt className={dt}>Téléphone</dt>
                <dd className="m-0">
                  {record.billing.phone ? (
                    <a href={`tel:${record.billing.phone.replace(/[^\d+]/g, "")}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                      {record.billing.phone}
                    </a>
                  ) : (
                    <span className="text-texte-discret">Non renseigné</span>
                  )}
                </dd>
              </div>
              <div>
                <dt className={dt}>Adresse</dt>
                <dd className="m-0">{record.billing.adresse ?? <span className="text-texte-discret">Non renseignée</span>}</dd>
              </div>
            </dl>
          </section>
        )}

        {c.expenses_count === 0 && c.revenues_count === 0 ? (
          <p className="m-0 rounded-xl border border-encre/7 px-4 py-6 text-center text-sm text-encre-douce" data-testid="fournisseur-vide">
            Aucune pièce pour ce fournisseur sur cette période.
          </p>
        ) : (
          <>
            <ByPeriod fiche={record} />
            <Breakdown fiche={record} />
          </>
        )}

        <RecordList fiche={record} sorte="depense" />
        <RecordList fiche={record} sorte="recette" />
        <Transactions fiche={record} />
      </div>
    </article>
  );
}

// ── Ce que montrait la page v1 d'un fournisseur (`administratio/suppliers/show`) ──

const sectionTitleClass = "m-0 mb-2 text-sm font-black text-encre";

// Les années où le fournisseur a des pièces : choisir l'une change l'exercice de l'écran
// (comme la v1 alignait l'exercice de la barre), « Tout » les prend toutes.
function NavPeriod({ annees: years, recordYear }: { annees: number[]; recordYear: number | null }) {
  const [params] = useSearchParams();
  // Sans exercice dans l'adresse, la fiche a quand même été lue sur une année : c'est elle qu'on marque.
  const current = params.get("fiscal_year") ?? (recordYear ? String(recordYear) : null);
  const choice: [string, string][] = [["all", "Tout"], ...years.slice(0, 5).map((a): [string, string] => [String(a), String(a)])];
  if (years.length === 0) return null;
  return (
    <nav aria-label="Période du fournisseur" data-testid="fournisseur-periode" className="mt-3 flex flex-wrap gap-1">
      {choice.map(([value, label]) => (
        <Link
          key={value}
          to={withIt(params, { fiscal_year: value })}
          aria-current={current === value ? "page" : undefined}
          className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl px-3 text-sm font-bold text-encre-douce hover:bg-survol-liste aria-[current=page]:bg-encre/7 aria-[current=page]:text-encre ${focus}`}
        >
          {label}
        </Link>
      ))}
    </nav>
  );
}

function ByPeriod({ fiche: record }: { fiche: SupplierRecord }) {
  const [params] = useSearchParams();
  const p = record.by_period;
  const client = record.chiffres.revenues_count > 0;
  const th = "px-3 py-2 text-right text-xs font-bold text-encre-douce";
  const td = "px-3 py-2 text-right tabular-nums";
  return (
    <section data-testid="fournisseur-par-periode">
      <h3 className={sectionTitleClass}>{p.mode === "trimestre" ? `Par trimestre (${p.annee})` : "Par année"}</h3>
      <div className="overflow-x-auto rounded-xl border border-encre/7">
        <table className="min-w-full text-sm">
          <caption className="sr-only">{p.mode === "trimestre" ? `Chiffres du fournisseur par trimestre de ${p.annee}` : "Chiffres du fournisseur par année"}</caption>
          <thead className="bg-fond-vide/60">
            <tr>
              <th scope="col" className="px-3 py-2 text-left text-xs font-bold text-encre-douce">Période</th>
              <th scope="col" className={th}>Dépenses HTVA</th>
              <th scope="col" className={th}>TVA</th>
              <th scope="col" className={th}>Dépenses TTC</th>
              {client && <th scope="col" className={th}>Recettes TTC</th>}
              <th scope="col" className={th}>Pièces</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-encre/7">
            {p.lignes.map((r) => (
              <tr key={r.periode} data-testid="fournisseur-periode-ligne">
                <th scope="row" className="px-3 py-2 text-left font-bold text-encre">
                  {r.annee ? (
                    <Link to={withIt(params, { fiscal_year: String(r.annee) })} className={`inline-flex min-h-11 min-w-11 items-center ${linkClass}`}>
                      {r.periode}
                    </Link>
                  ) : (
                    r.periode
                  )}
                </th>
                <td className={td}>{euros(r.depenses_ht)}</td>
                <td className={`${td} text-encre-douce`}>{euros(r.depenses_tva)}</td>
                <td className={`${td} font-bold`}>{euros(r.expenses_incl_vat)}</td>
                {client && <td className={`${td} font-bold`}>{euros(r.revenues_incl_vat)}</td>}
                <td className={`${td} text-encre-douce`}>{r.expenses_count + r.revenues_count}</td>
              </tr>
            ))}
          </tbody>
          {p.total && (
            <tfoot className="border-t border-encre/10 bg-fond-vide/60">
              <tr>
                <th scope="row" className="px-3 py-2 text-left text-xs font-bold text-encre-douce">Total</th>
                <td className={td}>{euros(p.total.depenses_ht)}</td>
                <td className={`${td} text-encre-douce`}>{euros(p.total.depenses_tva)}</td>
                <td className={`${td} font-bold`}>{euros(p.total.expenses_incl_vat)}</td>
                {client && <td className={`${td} font-bold`}>{euros(p.total.revenues_incl_vat)}</td>}
                <td className={`${td} text-encre-douce`}>{p.total.pieces}</td>
              </tr>
            </tfoot>
          )}
        </table>
      </div>
    </section>
  );
}

function Breakdown({ fiche: record }: { fiche: SupplierRecord }) {
  return (
    <section data-testid="fournisseur-repartition">
      <h3 className={sectionTitleClass}>Répartition HTVA</h3>
      <div className="flex flex-col gap-4 rounded-xl border border-encre/7 p-4">
        <Parts titre="Par pôle" help="Une dépense posée sur plusieurs pôles s'y partage à parts égales." parts={record.repartition.par_pole} testid="fournisseur-par-pole" />
        <Parts titre="Par catégorie" parts={record.repartition.par_categorie} testid="fournisseur-par-categorie" />
      </div>
    </section>
  );
}

function Parts({ titre: title, help: help, parts, testid }: { titre: string; help?: string; parts: PartSupplier[]; testid: string }) {
  const total = parts.reduce((sum, x) => sum + x.cents, 0) || 1;
  return (
    <div>
      <h4 className="m-0 mb-1 text-xs font-bold text-encre-douce">{title}</h4>
      {help && <p className="m-0 mb-2 text-xs text-texte-discret">{help}</p>}
      <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid={testid}>
        {parts.map((x) => (
          <li key={`${x.pole_id ?? "-"}-${x.libelle}`}>
            <div className="flex items-baseline justify-between gap-3 text-xs">
              <span className="min-w-0 truncate text-encre">
                {x.libelle} <span className="text-texte-discret">· {x.nb}</span>
              </span>
              <span className="flex-none font-bold tabular-nums text-encre">{euros(x.cents)}</span>
            </div>
            <div aria-hidden="true" className="mt-1 h-1.5 overflow-hidden rounded-full bg-tuile-lavande">
              <div className="h-full rounded-full bg-encre" style={{ width: `${Math.max(0, Math.round((x.cents / total) * 1000) / 10)}%`, ...(x.couleur ? { background: x.couleur } : {}) }} />
            </div>
          </li>
        ))}
      </ul>
    </div>
  );
}

// Les pièces de la sorte, la plus récente d'abord ; au-delà de ce que l'écran en lit, le lien mène à la liste.
function RecordList({ fiche: record, sorte: kind }: { fiche: SupplierRecord; sorte: "depense" | "recette" }) {
  const records = record.pieces.filter((p) => p.type === kind);
  const total = kind === "depense" ? record.records_total.depenses : record.records_total.recettes;
  // Comme la v1 : une liste vide ne s'affiche pas.
  if (records.length === 0) return null;
  const title = kind === "depense" ? "Dépenses" : "Recettes";
  return (
    <section data-testid={`fournisseur-${kind === "depense" ? "depenses" : "recettes"}`}>
      <div className="mb-2 flex flex-wrap items-baseline gap-2">
        <h3 className="m-0 text-sm font-black text-encre">{title}</h3>
        <span className="text-xs text-encre-douce">{total === 1 ? "1 pièce" : `${total} pièces`}</span>
        {total > records.length && (
          <AppLink url={kind === "depense" ? record.liens.depenses : record.liens.recettes} className={`ml-auto inline-flex min-h-11 items-center text-xs ${linkClass}`}>
            {`Voir les ${total} dans la liste`}
          </AppLink>
        )}
      </div>
      <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0">
        {records.map((p) => (
          <li key={`${p.type}-${p.id}`}>
            <AppLink url={p.url} className={`flex min-h-11 items-center justify-between gap-3 px-3 py-2 text-sm no-underline hover:bg-survol-liste ${focus}`}>
              <span className="min-w-0">
                <span className="block text-xs font-bold text-encre-douce">{[title.slice(0, -1), day(p.date)].filter(Boolean).join(" · ")}</span>
                <span className="block truncate text-encre">{p.libelle ?? "Sans libellé"}</span>
              </span>
              <span className="flex-none font-bold tabular-nums">{euros(p.amount_cents)}</span>
            </AppLink>
          </li>
        ))}
      </ul>
    </section>
  );
}

function Transactions({ fiche: record }: { fiche: SupplierRecord }) {
  const { a_rapprocher: waiting, rapproches: reconciled } = record.mouvements;
  if (waiting.total === 0 && reconciled.total === 0) return null;
  return (
    <section data-testid="fournisseur-mouvements">
      <h3 className={sectionTitleClass}>Mouvements bancaires</h3>
      <div className="flex flex-col gap-4">
        <TransactionColumn titre="À rapprocher" help="Mouvements à son nom qui attendent encore leur pièce." mouvements={waiting} vide="Aucun mouvement en attente." reconcile testid="fournisseur-mouvements-a-rapprocher" />
        <TransactionColumn titre="Rapprochés" mouvements={reconciled} vide="Aucun mouvement bancaire rapproché sur cette période." testid="fournisseur-mouvements-rapproches" />
      </div>
    </section>
  );
}

function TransactionColumn({
  titre: title,
  help: help,
  mouvements: transactions,
  vide: empty,
  reconcile,
  testid,
}: {
  titre: string;
  help?: string;
  mouvements: TransactionSupplier;
  vide: string;
  reconcile?: boolean;
  testid: string;
}) {
  return (
    <div data-testid={testid}>
      <div className="mb-1 flex items-baseline gap-2">
        <h4 className="m-0 text-xs font-bold text-encre">{title}</h4>
        <span className="text-xs text-encre-douce">{transactions.total}</span>
      </div>
      {help && transactions.total > 0 && <p className="m-0 mb-2 text-xs text-texte-discret">{help}</p>}
      {transactions.lignes.length === 0 ? (
        <p className="m-0 rounded-xl border border-encre/7 px-3 py-3 text-xs text-encre-douce">{empty}</p>
      ) : (
        <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0">
          {transactions.lignes.map((m) => (
            <li key={m.id} data-testid="fournisseur-mouvement" className="flex items-center gap-3 px-3 py-2 text-sm">
              <span className="w-20 flex-none text-xs tabular-nums text-encre-douce">{day(m.date)}</span>
              <span className="min-w-0 flex-1">
                <span className="block truncate text-encre">{m.contrepartie ?? m.libelle ?? "–"}</span>
                <span className="block truncate text-xs text-encre-douce">{[m.compte, m.contrepartie ? m.libelle : null].filter(Boolean).join(" · ")}</span>
              </span>
              <span className="flex-none font-bold tabular-nums">{euros(m.amount_cents)}</span>
              {reconcile && (
                <AppLink url={m.url} className={`inline-flex min-h-11 flex-none items-center rounded-full border border-encre/10 px-3 text-xs font-bold text-encre hover:bg-survol-liste ${focus}`}>
                  Rapprocher<span className="sr-only"> le mouvement du {day(m.date)}</span>
                </AppLink>
              )}
            </li>
          ))}
        </ul>
      )}
      {transactions.total > transactions.lignes.length && (
        <p className="m-0 mt-1 text-xs text-encre-douce">Les {transactions.lignes.length} premiers sont affichés, sur {transactions.total}.</p>
      )}
    </div>
  );
}

// ── La fiche de facturation (v1 `administratio/suppliers/edit`) ─────────────

const CONTACT_LABELS: Record<ContactField, string> = {
  organisation_name: "Nom de l'organisation",
  first_name: "Prénom",
  last_name: "Nom",
  vat_number: "N° de TVA",
  email: "E-mail de facturation",
  street: "Rue et numéro",
  postal_code: "Code postal",
  city: "Ville",
  country: "Pays",
};

function InvoicingForm({
  id,
  contact,
  onCancel,
  onRefusal,
  onSaved,
}: {
  id: number;
  contact: NonNullable<SupplierRecord["contact"]>;
  onCancel: () => void;
  // Un refus efface l'annonce d'un enregistrement précédent.
  onRefusal: () => void;
  onSaved: () => Promise<void>;
}) {
  const fields: ContactField[] = [
    ...(contact.kind === "organisation" ? (["organisation_name"] as const) : (["first_name", "last_name"] as const)),
    "vat_number",
    "email",
    "street",
    "postal_code",
    "city",
    "country",
  ];
  const [v, setV] = useState<Record<string, string>>(() => Object.fromEntries(fields.map((c) => [c, contact[c] ?? ""])));
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [invalid, setInvalid] = useState<Record<string, string[]>>({});
  const formId = useId();
  const first = useRef<HTMLInputElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  useEffect(() => first.current?.focus(), []);
  // Chaque refus met le focus sur l'alerte, après le rendu qui la montre.
  const [nbRefusal, setNbRefusal] = useState(0);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setError(null);
    setInvalid({});
    try {
      await editSupplier(id, Object.fromEntries(fields.map((c) => [c, v[c] ?? ""])));
      await onSaved();
    } catch (err) {
      const refusal = refusalOf(err);
      onRefusal();
      setInvalid(refusal.fields ?? {});
      setError(refusalMessage(refusal, "La fiche n'a pas pu être enregistrée. Réessaie."));
      setNbRefusal((n) => n + 1);
    } finally {
      setSending(false);
    }
  };

  const field = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
  return (
    <form onSubmit={send} aria-label="Modifier la fiche de facturation" noValidate className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/60 p-4">
      <h3 className="m-0 text-sm font-black text-encre">Fiche de facturation</h3>
      {error && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {error}
        </p>
      )}
      <div className="grid gap-3 sm:grid-cols-2">
        {fields.map((c, i) => {
          const messages = invalid[c];
          return (
            <label key={c} className={`flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret ${c === "street" || c === "organisation_name" ? "sm:col-span-2" : ""}`}>
              {CONTACT_LABELS[c]}
              <input
                ref={i === 0 ? first : undefined}
                type={c === "email" ? "email" : "text"}
                autoComplete="off"
                value={v[c] ?? ""}
                onChange={(e) => setV({ ...v, [c]: e.target.value })}
                aria-invalid={messages?.length ? true : undefined}
                aria-describedby={messages?.length ? `${formId}-${c}` : undefined}
                className={field}
              />
              {messages?.length ? (
                <span id={`${formId}-${c}`} className="font-normal text-alerte">
                  {messages.join(" ")}
                </span>
              ) : null}
            </label>
          );
        })}
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={sending} className={`${buttonClass} bg-encre text-white disabled:opacity-60`}>
          {sending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
          Annuler
        </button>
      </div>
    </form>
  );
}
