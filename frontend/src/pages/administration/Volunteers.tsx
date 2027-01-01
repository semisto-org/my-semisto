import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { toInput } from "../../lib/enteredAmount";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, refusalMessage, refusalOf, type Columns } from "../../api/administration";
import {
  createFlatRate,
  removeFlatRate,
  useVolunteer,
  useVolunteers,
  type Check,
  type VolunteerRecord,
  type FlatRateForm,
  type VolunteerRow,
  type VolunteerList,
  type VolunteerPayment,
  type FlatRateInput,
} from "../../api/administrationVolunteers";
import { ApiError } from "../../api/client";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import { RecordLoading, Close, OpeningLabel, OpenDetail, withIt as withBase, day, rowLink, useRecordTitle } from "./SharedRecords";
import { SearchedChoice, localSearcher } from "./SearchSelect";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A19) : les Volontaires d'Administratif (v1 `administratio/volunteers`).
// La liste nominative annuelle des défraiements, une ligne par personne (notes
// de frais km et forfaits), confrontée au barème légal de l'année ; la fiche
// d'une personne dans le tiroir (`?person=<clé>`) ; et pour un admin du hub,
// enregistrer un défraiement forfaitaire (`?allowance=1`) ou retirer un forfait
// pas encore payé. Les plafonds légaux (par jour, par an, majoré, cumul avec
// les km) sont tenus par le serveur, comme en v1 : ce qui en sort est refusé.

const BASE = "/administration/volunteers";
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(BASE, params, changes);

const number = (n: number, decimals = 1) => new Intl.NumberFormat("fr-BE", { maximumFractionDigits: decimals }).format(n);
const byKm = (value: number, decimals: number) =>
  `${new Intl.NumberFormat("fr-BE", { minimumFractionDigits: decimals, maximumFractionDigits: decimals }).format(value)} € / km`;
const today = () => new Date().toISOString().slice(0, 10);
// « 44,02 », tel qu'on le retape dans le champ montant.

const TONES: Record<Check["tone"], string> = {
  alerte: "bg-tuile-rose text-ton-erreur",
  attention: "bg-tuile-ble text-ton-attention",
  ok: "bg-tuile-pousse text-ton-succes",
};

export function Volunteers() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = useVolunteers(params, lens === true);
  const person = params.get("person");
  const flatRate = params.get("allowance") === "1";
  const [announcement, setAnnouncement] = useState("");
  // Une personne qui quitte la liste (son dernier défraiement retiré) : le
  // focus va à la rangée voisine, sinon au titre.
  const backAfter = useRef<number | null | undefined>(undefined);

  const setColumns = (c: Columns) =>
    client.setQueriesData<VolunteerList>({ queryKey: ["administratif", "volontaires"] }, (d) => (d ? { ...d, columns: c } : d));

  return (
    <AdministrationFrame
      title="Volontaires"
      screen="volunteers"
      lens={lens}
      query={query}
      subtitle={(l) => l.subtitle}
      actions={(l) => (
        <>
          <a href={l.csv} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
            Liste nominative (CSV)
          </a>
          {l.gestures.add && (
            <Link
              to={withIt(params, { allowance: "1", person: null })}
              data-testid="ouvrir-forfait"
              className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}
            >
              Enregistrer un défraiement forfaitaire
            </Link>
          )}
        </>
      )}
    >
      {(l) => {
        // Le tableau numérote ses rangées : une personne y a son rang (1, 2…).
        const ranks = new Map(l.rows.map((r, i) => [r.key, i + 1]));
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <p role="status" className="sr-only" data-testid="annonce">
              {announcement}
            </p>
            <div className="grid gap-4 lg:grid-cols-2">
              <RateScale list={l} />
              <section className={`${cardClass} p-5`} aria-labelledby="loi-titre" data-testid="obligations">
                <h2 id="loi-titre" className="m-0 text-base font-black text-encre">
                  Ce que la loi demande
                </h2>
                <ul className="mb-0 mt-3 flex list-disc flex-col gap-1.5 pl-5 text-sm text-encre-douce">
                  {l.obligations.map((o) => (
                    <li key={o}>{o}</li>
                  ))}
                </ul>
              </section>
            </div>
            <dl className="m-0 grid gap-4 sm:grid-cols-3" data-testid="indicateurs">
              {[
                ["Personnes défrayées", String(l.totals.people)],
                ["Kilomètres remboursés", number(Math.round(l.totals.km), 0)],
                ["Montant remboursé", euros(l.totals.amount_cents)],
              ].map(([label, value]) => (
                <div key={label} className={`${cardClass} p-4`}>
                  <dt className="text-xs font-bold text-texte-discret">{label}</dt>
                  <dd className="m-0 mt-1 text-2xl font-black tabular-nums text-encre">{value}</dd>
                </div>
              ))}
            </dl>
            <h2 className="m-0 text-lg font-black text-encre">
              Défraiements {l.year} <span className="text-sm font-bold text-texte-discret">({l.totals.people})</span>
            </h2>
            {l.rows.length === 0 ? (
              <p className={`${cardClass} m-0 p-6 text-encre-douce`} data-testid="liste-vide">
                {l.empty}
              </p>
            ) : (
              <Table<VolunteerRow>
                caption={`Défraiements ${l.year}`}
                columns={l.columns}
                definitions={definitions(l, params)}
                rows={l.rows}
                itemKey={(r) => ranks.get(r.key) ?? 0}
                current={person ? (ranks.get(person) ?? null) : null}
                labelFooter={`Total · ${l.totals.people === 1 ? "1 personne" : `${l.totals.people} personnes`}`}
                onColumns={setColumns}
                onOpen={(r) => navigate(withIt(params, { person: r.key, allowance: null }))}
                open_action={(r) => <OpenDetail to={withIt(params, { person: r.key, allowance: null })} name={r.name} />}
              />
            )}
            {person !== null && (
              <PersonDrawer
                itemKey={person}
                title={l.rows.find((r) => r.key === person)?.name ?? null}
                onClose={() => navigate(withIt(params, { person: null }), { replace: true })}
                announce={setAnnouncement}
                onPart={(message) => {
                  const i = l.rows.findIndex((r) => r.key === person);
                  const neighbour = i < 0 ? null : (l.rows[i + 1] ?? l.rows[i - 1]);
                  // Le rang que la voisine aura une fois la personne partie.
                  backAfter.current = neighbour ? l.rows.filter((r) => r.key !== person).indexOf(neighbour) + 1 : null;
                  client.setQueriesData<VolunteerList>({ queryKey: ["administratif", "volontaires"] }, (x) =>
                    x ? { ...x, rows: x.rows.filter((r) => r.key !== person) } : x,
                  );
                  void client.invalidateQueries({ queryKey: ["administratif", "volontaires"] });
                  setAnnouncement(message);
                  navigate(withIt(params, { person: null }), { replace: true });
                }}
                return_to={() => {
                  const target = backAfter.current;
                  if (target === undefined) return null;
                  backAfter.current = undefined;
                  return rowLink(target);
                }}
              />
            )}
            {flatRate && l.form && (
              <FlatRateDrawer
                form={l.form}
                onClose={() => navigate(withIt(params, { allowance: null }), { replace: true })}
                onSaved={(key, year, structure, message) => {
                  void client.invalidateQueries({ queryKey: ["administratif", "volontaires"] });
                  void client.invalidateQueries({ queryKey: ["administratif", "volontaire"] });
                  void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
                  void client.invalidateQueries({ queryKey: ["administratif", "depenses"] });
                  setAnnouncement(message);
                  // Comme la v1 : la liste de l'année du défraiement, et sa personne ouverte.
                  const filter = params.get("structure_id");
                  navigate(
                    withIt(params, {
                      allowance: null,
                      person: key,
                      fiscal_year: String(year),
                      structure_id: filter && structure && structure !== filter ? structure : filter,
                    }),
                    { replace: true },
                  );
                }}
              />
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

// ── Le barème et les colonnes ────────────────────────────────────────────────

function RateScale({ list: list }: { list: VolunteerList }) {
  const b = list.fee_scale;
  const row = (label: string, value: ReactNode, testid?: string) => (
    <div className="flex justify-between gap-4" data-testid={testid}>
      <dt className="text-texte-discret">{label}</dt>
      <dd className="m-0 text-right tabular-nums text-encre">{value}</dd>
    </div>
  );
  return (
    <section className={`${cardClass} p-5`} aria-labelledby="bareme-titre" data-testid="bareme">
      <h2 id="bareme-titre" className="m-0 text-base font-black text-encre">
        Barème légal
      </h2>
      <dl className="mb-0 mt-3 flex flex-col gap-2 text-sm">
        {row(
          "Plafond voiture (frais réels)",
          b.car_km ? (
            <>
              {byKm(Number(b.car_km), 4)}
              {b.car_km_from && b.car_km_to && (
                <span className="block text-xs text-texte-discret">
                  du {day(b.car_km_from)} au {day(b.car_km_to)}
                </span>
              )}
            </>
          ) : (
            <span className="text-texte-discret">Barème à mettre à jour</span>
          ),
        )}
        {row(
          "Tarif du hub",
          <>
            <span className={b.hub_rate_above ? "font-bold text-ton-erreur" : undefined}>{byKm(b.hub_rate_cents / 100, 2)}</span>
            {b.hub_rate_above !== null && (
              <span className={`block text-xs ${b.hub_rate_above ? "text-ton-erreur" : "text-ton-succes"}`}>
                {b.hub_rate_above ? "Au-dessus du plafond : l'excédent est imposable" : "Sous le plafond"}
              </span>
            )}
          </>,
          "taux-hub",
        )}
        {b.flat_rate ? (
          <>
            {row(
              "Défraiement forfaitaire",
              <>
                {euros(b.flat_rate.day_cents)} par jour, {euros(b.flat_rate.an_cents)} par an
                <span className="block text-xs text-texte-discret">
                  {b.flat_rate.an_majore_cents
                    ? `${euros(b.flat_rate.an_majore_cents)} par an pour les catégories spéciales (sport, garde de nuit, transport de malades)`
                    : "Plafond majoré des catégories spéciales pas encore publié : le plafond ordinaire s'applique."}
                </span>
              </>,
              "forfait",
            )}
            {b.flat_rate.bike && row("Plafond vélo", byKm(Number(b.flat_rate.bike), 2))}
          </>
        ) : (
          <p className="m-0 text-xs text-texte-discret">{b.unknown_flat_rate}</p>
        )}
      </dl>
      <p className="mb-0 mt-3 text-xs text-texte-discret">{b.running_total}</p>
    </section>
  );
}

function Checks({ checks: checks }: { checks: Check[] }) {
  return (
    <span className="flex flex-wrap gap-1">
      {checks.map((c) => (
        <span key={c.key} className={`rounded-full px-2 py-0.5 text-xs font-bold ${TONES[c.tone]}`} data-check={c.key}>
          {c.label}
        </span>
      ))}
    </span>
  );
}

function definitions(list: VolunteerList, params: URLSearchParams): Record<string, DefinitionColumn<VolunteerRow>> {
  const expenseClaims = (n: number) => (n === 1 ? "1 défraiement" : `${n} défraiements`);
  return {
    person: { render: (r) => <OpeningLabel to={withIt(params, { person: r.key, allowance: null })} name={r.name} /> },
    email: { render: (r) => r.email && <span className="block max-w-60 truncate text-encre-douce">{r.email}</span> },
    payments: {
      render: (r) => <span className="whitespace-nowrap text-encre-douce">{expenseClaims(r.payments)}</span>,
      total: expenseClaims(list.totals.payments),
    },
    forfait: { right: true, render: (r) => (r.flat_rate_cents === null ? null : euros(r.flat_rate_cents)), total: euros(list.totals.flat_rate_cents) },
    km: { right: true, render: (r) => number(r.km), total: `${number(list.totals.km)} km` },
    amount: { right: true, render: (r) => <span className="font-bold text-encre">{euros(r.amount_cents)}</span>, total: euros(list.totals.amount_cents) },
    control: { render: (r) => <Checks checks={r.checks} /> },
  };
}

// ── Le tiroir d'une personne ─────────────────────────────────────────────────

function PersonDrawer({
  itemKey: key,
  title: title,
  onClose,
  announce,
  onPart,
  return_to: back,
}: {
  itemKey: string;
  title: string | null;
  onClose: () => void;
  announce: (message: string) => void;
  onPart: (message: string) => void;
  return_to: () => HTMLElement | null;
}) {
  const [params] = useSearchParams();
  const query = useVolunteer(key, params);
  const titleId = useId();
  const notFound = query.error instanceof ApiError && query.error.status === 404;
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {query.data ? (
        <RecordView record_sheet={query.data} titleId={titleId} onClose={onClose} announce={announce} onPart={onPart} />
      ) : (
        <RecordLoading
          titleId={titleId}
          title={title ?? "Volontaire"}
          error={notFound ? "Cette personne n'a pas de défraiement dans cette liste." : query.isError ? "Impossible de charger cette fiche." : null}
          onClose={onClose}
        />
      )}
    </SideDrawer>
  );
}

function RecordView({
  record_sheet: record,
  titleId,
  onClose,
  announce,
  onPart,
}: {
  record_sheet: VolunteerRecord;
  titleId: string;
  onClose: () => void;
  announce: (message: string) => void;
  onPart: (message: string) => void;
}) {
  const client = useQueryClient();
  const title = useRecordTitle();
  // Le forfait dont la confirmation est ouverte, et celui à qui rendre le focus.
  const [removal, setRemoval] = useState<number | null>(null);
  const [back, setBack] = useState<number | null>(null);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nbRefusal, setNbRefusal] = useState(0);
  const alert = useRef<HTMLParagraphElement>(null);
  const buttons = useRef<Record<number, HTMLButtonElement | null>>({});
  const confirm = useRef<HTMLButtonElement>(null);

  // La confirmation ouverte : le focus va à son bouton (elle n'a pas de champ).
  useEffect(() => {
    if (removal !== null) confirm.current?.focus();
  }, [removal]);
  // Refermée (Annuler) : au bouton « Retirer » s'il est encore là, sinon au titre.
  useEffect(() => {
    if (removal !== null || back === null) return;
    const b = buttons.current[back];
    (b?.isConnected ? b : title.current)?.focus();
    setBack(null);
  }, [removal, back, record, title]);
  useEffect(() => {
    if (nbRefusal) alert.current?.focus();
  }, [nbRefusal]);

  const remove = async (p: VolunteerPayment) => {
    if (sending || p.flat_rate_id === null) return;
    setSending(true);
    setError(null);
    try {
      const r = await removeFlatRate(p.flat_rate_id);
      // Son seul défraiement de l'année : la personne quitte la liste.
      if (record.payments.length === 1) {
        onPart(r.message);
        return;
      }
      await Promise.all([
        client.invalidateQueries({ queryKey: ["administratif", "volontaire"] }),
        client.invalidateQueries({ queryKey: ["administratif", "volontaires"] }),
      ]);
      void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
      void client.invalidateQueries({ queryKey: ["administratif", "depenses"] });
      announce(r.message);
      setRemoval(null);
      setBack(p.flat_rate_id);
    } catch (e) {
      announce("");
      const refusal = refusalOf(e);
      setError(refusalMessage(refusal, "Le retrait n'a pas abouti. Réessaie."));
      setNbRefusal((n) => n + 1);
    } finally {
      setSending(false);
    }
  };

  const dt = "text-xs font-bold text-texte-discret";
  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex items-center gap-2 text-xs text-texte-discret">
          <span className="font-bold">Défraiements {record.year}</span>
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.name}
        </h2>
        {record.email && <p className="m-0 text-sm text-texte-discret">{record.email}</p>}
      </header>
      <div className="flex flex-col gap-6 px-6 py-5">
        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm" data-testid="faits">
          {[
            ["Kilomètres", number(record.done.km)],
            ["Montant", euros(record.done.amount_cents)],
            ["Forfaits", record.done.flat_rate_cents === null ? "Aucun" : euros(record.done.flat_rate_cents)],
            ["Défraiements", String(record.done.payments)],
          ].map(([label, value]) => (
            <div key={label}>
              <dt className={dt}>{label}</dt>
              <dd className="m-0 mt-0.5 tabular-nums text-encre">{value}</dd>
            </div>
          ))}
          <div className="col-span-2">
            <dt className={dt}>Contrôle</dt>
            <dd className="m-0 mt-1">
              <Checks checks={record.checks} />
            </dd>
          </div>
        </dl>
        {error && (
          <p
            ref={alert}
            role="alert"
            tabIndex={-1}
            className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none"
            data-testid="erreur-retrait"
          >
            {error}
          </p>
        )}
        <section aria-labelledby="defraiements-titre">
          <h3 id="defraiements-titre" className="m-0 text-sm font-black text-encre">
            Défraiements de l'année
          </h3>
          <ul className="m-0 mt-2 list-none divide-y divide-encre/7 p-0 text-sm" data-testid="paiements">
            {record.payments.map((p) => (
              <li key={`${p.regime}-${p.reference}`} className="flex flex-col gap-2 py-2" data-testid="paiement">
                <div className="flex items-start justify-between gap-3">
                  <span className="min-w-0 text-encre-douce">
                    <span className="tabular-nums">{day(p.date)}</span> · <span className="font-mono text-xs text-texte-discret">{p.reference}</span>
                    <span className="block text-xs text-texte-discret">
                      {detail(p)}
                      {p.above && <span className="text-ton-erreur"> · au-dessus du plafond</span>}
                    </span>
                  </span>
                  <span className="flex-none tabular-nums text-encre">{euros(p.amount_cents)}</span>
                </div>
                {p.retirable && p.flat_rate_id !== null && removal !== p.flat_rate_id && (
                  <button
                    type="button"
                    ref={(b) => {
                      buttons.current[p.flat_rate_id!] = b;
                    }}
                    aria-label={`Retirer le défraiement du ${day(p.date)}`}
                    onClick={() => {
                      setError(null);
                      setRemoval(p.flat_rate_id);
                    }}
                    className={`inline-flex min-h-11 min-w-11 items-center self-start text-sm font-bold text-ton-erreur underline ${focus}`}
                  >
                    Retirer
                  </button>
                )}
                {removal === p.flat_rate_id && p.flat_rate_id !== null && (
                  <div className="flex flex-col gap-2 rounded-xl bg-tuile-rose p-3" data-testid="confirmer-retrait">
                    <p className="m-0 text-sm text-ton-erreur">Retirer ce défraiement ? Sa dépense, pas encore payée, est supprimée avec motif au journal.</p>
                    <div className="flex flex-wrap gap-2">
                      <button
                        ref={confirm}
                        type="button"
                        aria-disabled={sending || undefined}
                        onClick={() => void remove(p)}
                        className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
                      >
                        {sending ? "Retrait…" : "Retirer le défraiement"}
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setRemoval(null);
                          setBack(p.flat_rate_id);
                        }}
                        className={secondaryClass}
                      >
                        Annuler
                      </button>
                    </div>
                  </div>
                )}
              </li>
            ))}
          </ul>
        </section>
      </div>
    </div>
  );
}

function detail(p: VolunteerPayment) {
  if (p.regime === "forfait") {
    const days = p.days === 1 ? "forfait, 1 jour" : `forfait, ${p.days ?? 0} jours`;
    return `${days}${p.subject ? ` (${p.subject})` : ""}${p.special_category ? " · catégorie spéciale" : ""}`;
  }
  return `${number(p.km ?? 0)} km à ${((p.rate_cents ?? 0) / 100).toFixed(2).replace(".", ",")} €`;
}

// ── Le formulaire d'un défraiement forfaitaire ───────────────────────────────

type Field = "nom" | "email" | "date" | "jours" | "montant";
const ORDER: Field[] = ["nom", "email", "date", "jours", "montant"];
// Les champs du modèle, rendus aux champs du formulaire.
const FIELDS: Record<string, Field> = {
  volunteer_name: "nom",
  volunteer_email: "email",
  on: "date",
  days: "jours",
  amount_cents: "montant",
  amount_euros: "montant",
};
const MISSING_PERSON = "Choisis un membre ou écris le nom du volontaire.";

function FlatRateDrawer({
  form: form,
  onClose,
  onSaved,
}: {
  form: FlatRateForm;
  onClose: () => void;
  onSaved: (key: string, year: number, structure: string | null, message: string) => void;
}) {
  const titleId = useId();
  const id = useId();
  const title = useRecordTitle();
  const [v, setV] = useState<FlatRateInput>({
    user_id: "",
    volunteer_name: "",
    volunteer_email: "",
    structure_id: form.structure_id ? String(form.structure_id) : "",
    on: today(),
    days: "1",
    amount_euros: "",
    purpose: "",
    special_category: false,
  });
  const [sending, setSending] = useState(false);
  const [errors, setErrors] = useState<Partial<Record<Field, string>>>({});
  const [general, setGeneral] = useState<string | null>(null);
  // Chaque refus : le focus va au premier champ en faute (sinon au résumé),
  // après le rendu qui pose `aria-invalid`, et le refus s'annonce.
  const [refusal, setRefusal] = useState(0);
  const [announcement, setAnnouncement] = useState("");
  const fields = useRef<Partial<Record<Field, HTMLInputElement | null>>>({});
  const summary = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (!refusal) return;
    const first = ORDER.find((c) => errors[c] && fields.current[c]?.isConnected);
    (first ? fields.current[first] : summary.current)?.focus();
  }, [refusal]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuse = (byField: Partial<Record<Field, string>>, other: string | null) => {
    setErrors(byField);
    setGeneral(other);
    const all = [...ORDER.flatMap((c) => (byField[c] ? [byField[c]] : [])), ...(other ? [other] : [])].join(" ");
    // Une espace insécable alterne : un même refus redit se réannonce.
    setAnnouncement((a) => (a.endsWith("\u00a0") ? all : `${all}\u00a0`));
    setRefusal((n) => n + 1);
  };

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    if (!v.user_id && !v.volunteer_name.trim()) return refuse({ nom: MISSING_PERSON }, null);
    if (!v.amount_euros.trim()) return refuse({ montant: "Indique le montant." }, null);
    setSending(true);
    try {
      const body = v.user_id ? { ...v, volunteer_name: "", volunteer_email: "" } : v;
      const r = await createFlatRate(body);
      onSaved(r.flat_rate.key, r.flat_rate.year, v.structure_id || null, r.message);
    } catch (err) {
      const r = refusalOf(err);
      if (r.code !== "invalid") {
        refuse({}, refusalMessage(r));
        return;
      }
      const byField: Partial<Record<Field, string>> = {};
      const other: string[] = [];
      for (const [key, messages] of Object.entries(r.fields ?? {})) {
        const c = FIELDS[key];
        if (c) byField[c] = [byField[c], ...messages].filter(Boolean).join(" ");
        else other.push(...messages);
      }
      // La personne manquante se dit sur le champ du nom.
      const i = other.indexOf(MISSING_PERSON);
      if (i >= 0 && !v.user_id) {
        other.splice(i, 1);
        byField.nom = MISSING_PERSON;
      }
      refuse(byField, other.length ? other.join(" ") : Object.keys(byField).length ? null : refusalMessage(r));
    } finally {
      setSending(false);
    }
  };

  const days = Math.max(1, Number(v.days) || 1);
  const dayCap = form.day_cents === null ? null : form.day_cents * days;
  const properties = (c: Field, help?: string) => ({
    ref: (el: HTMLInputElement | null) => {
      fields.current[c] = el;
    },
    "aria-invalid": errors[c] ? true : undefined,
    "aria-describedby": [errors[c] ? `${id}-${c}-erreur` : null, help].filter(Boolean).join(" ") || undefined,
    className: `${fieldClass} ${errors[c] ? "border-alerte" : "border-filet-champ"}`,
  });
  const message = (c: Field) =>
    errors[c] ? (
      <span id={`${id}-${c}-erreur`} className="text-xs font-normal text-alerte">
        {errors[c]}
      </span>
    ) : null;

  const searchMembers = useMemo(() => localSearcher(form.members.map((m) => ({ key: String(m.id), label: m.name }))), [form.members]);
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <form noValidate onSubmit={(e) => void send(e)} className="flex flex-col gap-4 p-6" data-testid="formulaire-forfait">
        <div className="flex items-start justify-between gap-2">
          <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Enregistrer un défraiement forfaitaire
          </h2>
          <Close onClose={onClose} />
        </div>
        <p className="m-0 text-xs text-texte-discret">
          Un forfait couvre des frais sans justificatif, dans les plafonds de l'année. Ce qui dépasse le barème est refusé : au-delà, tout ce que la personne a
          reçu dans l'année deviendrait imposable. La dépense « prête au paiement » est créée avec le défraiement, et se rapproche du virement.
        </p>
        <p className="sr-only" aria-live="assertive" data-testid="annonce-refus">
          {announcement}
        </p>
        {general && (
          <p
            ref={summary}
            tabIndex={-1}
            className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none"
            data-testid="erreur-forfait"
          >
            {general}
          </p>
        )}
        <label className={labelClass}>
          Membre
          <SearchedChoice
            value={v.user_id}
            chosenLabel={form.members.find((m) => String(m.id) === v.user_id)?.name ?? null}
            search={searchMembers}
            empty="Autre personne (nom ci-dessous)"
            label="Membre"
            onChoose={(key) => setV({ ...v, user_id: key })}
          />
        </label>
        {!v.user_id && (
          <div className="grid gap-4 sm:grid-cols-2">
            <label className={labelClass}>
              Nom (si pas membre)
              <input
                type="text"
                value={v.volunteer_name}
                onChange={(e) => setV({ ...v, volunteer_name: e.target.value })}
                autoComplete="off"
                {...properties("nom")}
              />
              {message("nom")}
            </label>
            <label className={labelClass}>
              E-mail
              <input
                type="email"
                value={v.volunteer_email}
                onChange={(e) => setV({ ...v, volunteer_email: e.target.value })}
                autoComplete="off"
                {...properties("email")}
              />
              {message("email")}
            </label>
          </div>
        )}
        {form.structures.length > 1 && (
          <label className={labelClass}>
            Structure
            <select value={v.structure_id} onChange={(e) => setV({ ...v, structure_id: e.target.value })} className={`${fieldClass} border-filet-champ`}>
              {form.structures.map((s) => (
                <option key={s.id} value={String(s.id)}>
                  {s.name}
                </option>
              ))}
            </select>
          </label>
        )}
        <div className="grid gap-4 sm:grid-cols-3">
          <label className={labelClass}>
            Date
            <input type="date" value={v.on} onChange={(e) => setV({ ...v, on: e.target.value })} {...properties("date")} />
            {message("date")}
          </label>
          <label className={labelClass}>
            Jours
            <input type="text" inputMode="numeric" value={v.days} onChange={(e) => setV({ ...v, days: e.target.value })} {...properties("jours")} />
            {message("jours")}
          </label>
          <label className={labelClass}>
            Montant (€)
            <input
              type="text"
              inputMode="decimal"
              value={v.amount_euros}
              placeholder={form.day_cents === null ? undefined : toInput(form.day_cents)}
              onChange={(e) => setV({ ...v, amount_euros: e.target.value })}
              {...properties("montant", dayCap === null ? undefined : `${id}-plafond`)}
            />
            {message("montant")}
          </label>
        </div>
        {dayCap !== null && (
          <p id={`${id}-plafond`} className="m-0 text-xs text-texte-discret" data-testid="plafond-jour">
            Plafond pour {days === 1 ? "1 jour" : `${days} jours`} : {euros(dayCap)}
          </p>
        )}
        <label className={labelClass}>
          Pour quoi (chantier, animation…)
          <input type="text" value={v.purpose} onChange={(e) => setV({ ...v, purpose: e.target.value })} className={`${fieldClass} border-filet-champ`} />
        </label>
        <label className="flex min-h-11 items-start gap-3 text-sm text-encre-douce">
          <input
            type="checkbox"
            checked={v.special_category}
            onChange={(e) => setV({ ...v, special_category: e.target.checked })}
            className={`mt-0.5 h-5 w-5 flex-none ${focus}`}
          />
          Catégorie spéciale (sport, garde de nuit, transport non urgent de malades) : plafond annuel majoré
        </label>
        <div className="flex flex-wrap gap-2">
          <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`}>
            {sending ? "Enregistrement…" : "Enregistrer"}
          </button>
          <button type="button" onClick={onClose} className={secondaryClass}>
            Annuler
          </button>
        </div>
      </form>
    </SideDrawer>
  );
}
