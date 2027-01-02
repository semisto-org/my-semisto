import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import type { Calculation, CalculationFields, PricePage } from "../../api/academyPrice";
import { euros } from "./SessionHeader";
import { help as helpClass, Block, button as buttonClass, field as fieldClass, danger, AMOUNT_ERROR, labelClass, Done, focus, readNumber, main as mainClass, Refusal, secondary as secondaryClass, check, toField, type Act, type Errors } from "./PriceShared";

// Le calcul du prix d'une session, d'après la section « Calcul du prix » de
// l'écran v1 `trainings#edit` (`price_estimates/_calculator`) : les coûts de la
// session et par participant·e, le remplissage visé, la marge, le prix pratiqué,
// et le prix conseillé qui se recalcule pendant qu'on tape. Le calcul est celui
// de `PriceEstimate` (et de `price_calculator_controller.js`), au centime près.
// « Enregistrer le calcul » et « Appliquer ce prix » partent à leur bouton.

const ROUNDING = 500;

// Ce que la v1 dit après chaque geste (`price_estimate.flash`).
const SAVED = "Calcul du prix enregistré.";
const DISTRIBUTED = "Le calcul repart du modèle de coûts du type.";
const SAVED_TEMPLATE = "Modèle de coûts enregistré.";

type Row = { key: string; id?: string; kind: string; per: "session" | "participant"; label: string; quantity: string; unit: string };

// Le calcul en direct lit comme la v1 : virgule acceptée, ce qui n'est pas un
// nombre vaut 0. L'envoi, lui, refuse une saisie qui n'est pas un nombre.
const number = (v: string) => parseFloat(v.replace(/[\s\u00a0\u202f]/g, "").replace(",", ".")) || 0;
const comma = (v: string | number) => String(v).replace(".", ",");

const LINE_ITEM_ERROR = "Indique le poste.";
const QUANTITY_ERROR = "Indique une quantité, par exemple 2 ou 1,5.";
const PARTICIPANTS_ERROR = "Indique un nombre entier de participant·es, ou laisse vide.";
const MARGIN_ERROR = "Indique une marge en pourcent, de 0 à 95.";
// La v1 affiche ses montants à deux décimales (« 1 550,00 € »).
const eur = (cents: number) => (cents / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR" });
const percent = (v: number) => comma(v);

let next = 0;
const newKey = () => `l${++next}`;

export type Result = {
  totals: number[];
  fixed: number;
  variables: number;
  participants: number;
  placeCost: number | null;
  totalCost: number | null;
  advised: { ttc: number; htva: number } | null;
  practice: { ttc: number; htva: number } | null;
  threshold: number | null | "jamais";
  retainedHtva: number | null;
  profit: number | null;
  margin: number | null;
  potShared: number | null;
};

// LE CALCUL, en direct : la même suite d'arrondis que la v1.
export function compute(rows: Row[], textParticipants: string, textMargin: string, textPractice: string, vat: number, rate: number | null): Result {
  const totals = rows.map((l) => Math.round(Math.max(number(l.quantity), 0) * Math.max(Math.round(number(l.unit) * 100), 0)));
  const sum = (per: string) => rows.reduce((s, l, i) => (l.per === per ? s + totals[i]! : s), 0);
  const fixed = sum("session");
  const variables = sum("participant");
  const participants = Math.max(parseInt(textParticipants, 10) || 0, 0);
  const margin = Math.min(Math.max(number(textMargin), 0), 95);
  const factor = 1 + vat / 100;
  const placeCost = participants > 0 ? Math.round(fixed / participants) + variables : null;
  const totalCost = participants > 0 ? fixed + variables * participants : null;
  const empty = { totals: totals, fixed, variables, participants, placeCost, totalCost, advised: null, practice: null, threshold: null, retainedHtva: null, profit: null, margin: null, potShared: null };
  if (!placeCost || placeCost <= 0) return empty;

  const exact = Math.round(placeCost / (1 - margin / 100));
  let ttc = Math.round((exact * factor) / ROUNDING) * ROUNDING;
  if (ttc <= 0) ttc = ROUNDING;
  const htva = Math.round(ttc / factor);
  const ttcPractice = Math.round(number(textPractice) * 100);
  const practice = ttcPractice > 0 ? { ttc: ttcPractice, htva: Math.round(ttcPractice / factor) } : null;
  const retainedHtva = practice ? practice.htva : htva;
  const unit = retainedHtva - variables;
  const profit = participants * unit - fixed;
  const revenue = participants * retainedHtva;
  return {
    ...empty,
    advised: { ttc, htva },
    practice,
    threshold: unit > 0 ? (fixed === 0 ? 0 : Math.ceil(fixed / unit)) : "jamais",
    retainedHtva,
    profit,
    margin: revenue > 0 ? Math.round((profit * 1000) / revenue) / 10 : null,
    potShared: rate !== null ? (profit > 0 && rate > 0 ? Math.round((profit * rate) / 100) : 0) : null,
  };
}

const textThreshold = (s: Result["threshold"]) =>
  s === null ? "" : s === "jamais" ? "jamais à ce prix" : s === 0 ? "dès la première inscription" : s === 1 ? "1 inscrit·e" : `${s} inscrit·es`;

function rowsOf(calculation: Calculation): Row[] {
  return calculation.estimation.lines.map((l) => ({
    key: newKey(),
    id: l.id,
    kind: l.kind,
    per: l.per,
    label: l.label,
    quantity: comma(l.quantity),
    unit: comma((l.unit_cents / 100).toFixed(2)),
  }));
}

// `modele` : le même calculateur règle le modèle de coûts d'un TYPE d'activité
// (`/academy/types/:id/costs`). Là, pas de session : ni prix actuel, ni « Appliquer
// ce prix » ; un seul bouton enregistre le modèle.
export function CalculationBlock({
  page,
  busy,
  can_act: act,
  echos,
  template: template = false,
  wording = { title: "Coûts habituels et prix conseillé", save: "Enregistrer le modèle de coûts", saved: SAVED_TEMPLATE },
}: {
  page: Pick<PricePage, "calculation" | "base">;
  busy: boolean;
  can_act: Act;
  echos: (key: string) => { refusal: string | null; ok: string };
  template?: boolean;
  // What the template mode says: the costs of a type, or those of an idea.
  wording?: { title: string; save: string; saved: string };
}) {
  const c = page.calculation;
  const e = c.estimation;
  const ids = useId();
  const [rows, setRows] = useState<Row[]>(() => rowsOf(c));
  const [participants, setParticipants] = useState(e.participants ? String(e.participants) : "");
  const [margin, setMargin] = useState(comma(e.margin_percent));
  const [practice, setPractice] = useState(toField(e.practiced_price_incl_vat_cents ?? 0));
  const [errors, setErrors] = useState<Errors>({});
  const [confirmedDistribute, setConfirmedDistribute] = useState(false);
  const toFocus = useRef<string | null>(null);
  const echo = echos("calcul");

  // « Repartir du modèle » relit un autre calcul : le formulaire le reprend.
  const source = e.source;
  const last = useRef(c);
  useEffect(() => {
    if (last.current === c) return;
    last.current = c;
    if (source !== "session" || template) {
      setRows(rowsOf(c));
      setParticipants(c.estimation.participants ? String(c.estimation.participants) : "");
      setMargin(comma(c.estimation.margin_percent));
      setPractice(template ? toField(c.estimation.practiced_price_incl_vat_cents ?? 0) : "");
      setErrors({});
    }
  }, [c, source, template]);

  useEffect(() => {
    const id = toFocus.current;
    if (!id) return;
    toFocus.current = null;
    document.getElementById(id)?.focus();
  }, [rows]);
  useEffect(() => {
    if (!confirmedDistribute) return;
    const r = requestAnimationFrame(() => document.getElementById(`${ids}-question`)?.focus());
    return () => cancelAnimationFrame(r);
  }, [confirmedDistribute, ids]);

  const r = compute(rows, participants, margin, practice, e.vat_rate, c.shared_pot_rate);

  // Le prix conseillé se recalcule en tapant : une région discrète l'annonce
  // après une pause, et seulement quand il change (l'aside n'est pas live).
  const advised = r.advised?.ttc ?? null;
  const [announcement, setAnnouncement] = useState("");
  const initialAnnouncement = useRef(advised);
  useEffect(() => {
    if (initialAnnouncement.current === advised) return;
    const t = setTimeout(() => {
      initialAnnouncement.current = advised;
      setAnnouncement(advised === null ? "Pas encore de prix." : `Prix conseillé : ${eur(advised)} TVAC.`);
    }, 800);
    return () => clearTimeout(t);
  }, [advised]);
  // Corriger un champ en erreur efface son erreur.
  const forget = (id: string) => {
    if (errors[id]) setErrors(({ [id]: _, ...remainder }) => remainder);
  };
  const SUFFIX = { label: "poste", quantity: "quantite", unit: "montant" } as const;
  const change = (key: string, field: "label" | "quantity" | "unit", value: string) => {
    forget(`${ids}-${key}-${SUFFIX[field]}`);
    setRows((ls) => ls.map((l) => (l.key === key ? { ...l, [field]: value } : l)));
  };
  const enter = (id: string, set: (v: string) => void) => (ev: { target: { value: string } }) => {
    forget(`${ids}-${id}`);
    set(ev.target.value);
  };
  const add = (per: "session" | "participant") => {
    const key = newKey();
    toFocus.current = `${ids}-${key}-poste`;
    setRows((ls) => [...ls, { key: key, kind: "other", per, label: "", quantity: "1", unit: "" }]);
  };
  const remove = (key: string, per: string) => {
    // Le focus va à la ligne d'après dans le groupe, sinon au bouton d'ajout.
    const group = rows.filter((l) => l.per === per);
    const i = group.findIndex((l) => l.key === key);
    const neighbourRecord = group[i + 1] ?? group[i - 1];
    toFocus.current = neighbourRecord ? `${ids}-${neighbourRecord.key}-poste` : `${ids}-ajouter-${per}`;
    setRows((ls) => ls.filter((l) => l.key !== key));
  };
  // Les champs dans l'ordre de l'écran ; null si l'un n'est pas valide (le
  // premier en erreur prend le focus), sinon ce que l'API lit, avec des points.
  const fields = (): CalculationFields | null => {
    const read = rows.map((l) => ({ l, q: readNumber(l.quantity), u: readNumber(l.unit, 4) }));
    const [m, pp] = [readNumber(margin), readNumber(practice)];
    const found = check([
      ...read.flatMap(({ l, q, u }): [string, string | null][] => [
        [`${ids}-${l.key}-poste`, l.kind === "other" && !l.label.trim() ? LINE_ITEM_ERROR : null],
        [`${ids}-${l.key}-quantite`, q === null || q === "" ? QUANTITY_ERROR : null],
        [`${ids}-${l.key}-montant`, u === null ? AMOUNT_ERROR : null],
      ]),
      [`${ids}-participants`, /^\d*$/.test(participants.trim()) ? null : PARTICIPANTS_ERROR],
      [`${ids}-marge`, m === null || Number(m) > 95 ? MARGIN_ERROR : null],
      [`${ids}-pratique`, pp === null ? AMOUNT_ERROR : null],
    ]);
    setErrors(found);
    if (Object.keys(found).length || m === null || pp === null) return null;
    return {
      participants: participants.trim(),
      margin_percent: m === "" ? "0" : m,
      practiced_price_euros: pp,
      lines: read.map(({ l, q, u }) => ({ ...(l.id ? { id: l.id } : {}), kind: l.kind, per: l.per, label: l.label.trim(), quantity: q ?? "1", unit_euros: u || "0" })),
    };
  };
  const send = (ev: FormEvent<HTMLFormElement>) => {
    ev.preventDefault();
    if (busy) return;
    const apply = !template && (ev.nativeEvent as SubmitEvent).submitter?.getAttribute("value") === "appliquer";
    const read = fields();
    if (!read) return;
    act(
      { gesture: "calcul", fields: read, appliquer: apply },
      apply
        ? (rep) => `Prix de la session mis à ${euros((rep as { applied?: { price_cents?: number } }).applied?.price_cents ?? 0)} TVAC.`
        : template
          ? wording.saved
          : SAVED,
      "calcul",
      "prix-calcul",
    );
  };
  // Les attributs d'un champ validé : son erreur, reliée et annoncée.
  const state = (id: string, other?: string) => ({
    id: `${ids}-${id}`,
    "aria-invalid": errors[`${ids}-${id}`] ? true : undefined,
    "aria-describedby": [other, errors[`${ids}-${id}`] ? `${ids}-${id}-erreur` : null].filter(Boolean).join(" ") || undefined,
  });
  const error = (id: string, className = "") =>
    errors[`${ids}-${id}`] ? (
      <p id={`${ids}-${id}-erreur`} className={`m-0 text-sm font-semibold text-alerte ${className}`}>
        {errors[`${ids}-${id}`]}
      </p>
    ) : null;

  const groups = [
    { per: "session" as const, title: "Coûts de la session", help: "Payés une fois, quel que soit le nombre d'inscrit·es.", add: "Ajouter un coût de la session" },
    { per: "participant" as const, title: "Coûts par participant·e", help: "Payés pour chaque inscrit·e.", add: "Ajouter un coût par participant·e" },
  ];
  const grid = "sm:grid-cols-[minmax(0,1fr)_7.5rem_8.5rem_6.5rem_2.75rem]";

  return (
    <Block id="prix-calcul" title={template ? wording.title : "Calcul du prix"}>
      <p className="m-0 text-sm text-texte-discret">Montants HTVA : la TVA de nos achats se récupère.</p>
      {(c.source || (c.distribute && !confirmedDistribute)) && (
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-lg bg-tuile-lavande px-3 py-2 text-sm text-encre">
        {c.source && <span>{c.source}</span>}
        {c.distribute && !confirmedDistribute && (
          <button id={`${ids}-repartir`} type="button" onClick={() => setConfirmedDistribute(true)} className={`inline-flex min-h-11 items-center font-semibold underline ${focus}`}>
            Repartir du modèle du type
          </button>
        )}
      </div>
      )}
      {confirmedDistribute && (
        <div className="flex flex-wrap items-center gap-3 rounded-lg bg-tuile-rose p-3">
          <p id={`${ids}-question`} tabIndex={-1} className="m-0 min-w-0 text-sm font-semibold text-alerte outline-none">
            Oublier le calcul de cette session et repartir du modèle de coûts du type ?
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={busy}
              onClick={() => act({ gesture: "calcul_repartir" }, DISTRIBUTED, "calcul", "prix-calcul", () => setConfirmedDistribute(false))}
              className={danger}
            >
              Repartir du modèle
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmedDistribute(false);
                requestAnimationFrame(() => document.getElementById(`${ids}-repartir`)?.focus());
              }}
              className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}

      <form onSubmit={send} noValidate className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_19rem]">
        <div className="flex min-w-0 flex-col gap-6">
          {groups.map((g) => {
            const members = rows.map((l, i) => ({ l, total: r.totals[i]! })).filter(({ l }) => l.per === g.per);
            return (
              <fieldset key={g.per} className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby={`${ids}-${g.per}-aide`}>
                <legend className="p-0 text-sm font-bold text-encre">{g.title}</legend>
                <p id={`${ids}-${g.per}-aide`} className={helpClass}>
                  {g.help}
                </p>
                <div aria-hidden="true" className={`hidden gap-2 text-xs font-bold uppercase tracking-wide text-texte-discret sm:grid ${grid}`}>
                  <span>Poste</span>
                  <span>Quantité</span>
                  <span className="text-right">Montant unitaire HTVA</span>
                  <span className="text-right">Total</span>
                  <span />
                </div>
                <ul className="m-0 flex list-none flex-col gap-3 p-0 sm:gap-2">
                  {members.map(({ l, total }) => {
                    const name = l.label.trim() || c.kinds[l.kind]?.label || "cette ligne";
                    return (
                      <li key={l.key} className={`grid grid-cols-2 items-end gap-2 border-b border-encre/7 pb-3 sm:items-center sm:border-0 sm:pb-0 ${grid}`}>
                        <label className={`${labelClass} col-span-2 sm:col-span-1`}>
                          <span className="sm:sr-only">Poste</span>
                          <input
                            {...state(`${l.key}-poste`)}
                            value={l.label}
                            onChange={(ev) => change(l.key, "label", ev.target.value)}
                            placeholder={c.kinds[l.kind]?.label}
                            className={fieldClass}
                          />
                        </label>
                        <div className={labelClass}>
                          <label htmlFor={`${ids}-${l.key}-quantite`} className="sm:sr-only">
                            Quantité
                          </label>
                          <span className="flex items-center gap-1.5">
                            <input
                              {...state(`${l.key}-quantite`, `${ids}-${l.key}-unite`)}
                              aria-label={`Quantité, ${name}`}
                              inputMode="decimal"
                              value={l.quantity}
                              onChange={(ev) => change(l.key, "quantity", ev.target.value)}
                              className={`${fieldClass} text-right tabular-nums`}
                            />
                            <span id={`${ids}-${l.key}-unite`} className="w-9 flex-none text-xs font-normal text-texte-discret">
                              {c.kinds[l.kind]?.unit ?? "×"}
                            </span>
                          </span>
                        </div>
                        <label className={labelClass}>
                          <span className="sm:sr-only">Montant unitaire HTVA (€)</span>
                          <input
                            {...state(`${l.key}-montant`)}
                            aria-label={`Montant unitaire HTVA (€), ${name}`}
                            inputMode="decimal"
                            value={l.unit}
                            onChange={(ev) => change(l.key, "unit", ev.target.value)}
                            placeholder="0,00"
                            className={`${fieldClass} text-right tabular-nums`}
                          />
                        </label>
                        <p className="m-0 flex min-h-11 items-center justify-start text-sm font-semibold tabular-nums text-encre sm:justify-end">
                          <span className="sr-only">Total : </span>
                          {eur(total)}
                        </p>
                        <button
                          type="button"
                          onClick={() => remove(l.key, l.per)}
                          aria-label={`Retirer la ligne ${name}`}
                          className={`inline-flex h-11 w-11 items-center justify-center justify-self-end rounded-lg text-texte-discret hover:bg-survol-liste hover:text-alerte ${focus}`}
                        >
                          <span aria-hidden="true">×</span>
                        </button>
                        {error(`${l.key}-poste`, "col-span-2 sm:col-span-5")}
                        {error(`${l.key}-quantite`, "col-span-2 sm:col-span-5")}
                        {error(`${l.key}-montant`, "col-span-2 sm:col-span-5")}
                      </li>
                    );
                  })}
                </ul>
                <p className="m-0">
                  <button id={`${ids}-ajouter-${g.per}`} type="button" onClick={() => add(g.per)} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                    {g.add}
                  </button>
                </p>
              </fieldset>
            );
          })}

          <div className="grid gap-4 border-t border-encre/10 pt-4 sm:grid-cols-3">
            <div className="flex min-w-0 flex-col gap-1">
              <label className={labelClass}>
                Participant·es visé·es
                <input {...state("participants", `${ids}-p-aide`)} inputMode="numeric" value={participants} onChange={enter("participants", setParticipants)} className={`${fieldClass} tabular-nums`} />
              </label>
              <p id={`${ids}-p-aide`} className={helpClass}>
                Le remplissage sur lequel on répartit les coûts de la session.
              </p>
              {error("participants")}
            </div>
            <div className="flex min-w-0 flex-col gap-1">
              <label className={labelClass}>
                Marge visée (%)
                <input {...state("marge", `${ids}-m-aide`)} inputMode="decimal" value={margin} onChange={enter("marge", setMargin)} className={`${fieldClass} tabular-nums`} />
              </label>
              <p id={`${ids}-m-aide`} className={helpClass}>
                Part du prix HTVA qui reste une fois les coûts payés.
              </p>
              {error("marge")}
            </div>
            <div className="flex min-w-0 flex-col gap-1">
              <label className={labelClass}>
                Prix pratiqué TVAC (€)
                <input
                  {...state("pratique", `${ids}-pp-aide`)}
                  inputMode="decimal"
                  value={practice}
                  onChange={enter("pratique", setPractice)}
                  placeholder={r.advised ? toField(r.advised.ttc) : undefined}
                  className={`${fieldClass} tabular-nums`}
                />
              </label>
              <p id={`${ids}-pp-aide`} className={helpClass}>
                Le prix qu'on demanderait vraiment. Vide : on suit le prix conseillé.
              </p>
              {error("pratique")}
            </div>
          </div>
        </div>

        <p role="status" className="sr-only">
          {announcement}
        </p>
        <aside aria-labelledby={`${ids}-resultat`} className="flex h-fit min-w-0 flex-col gap-4 rounded-xl border border-prune/15 bg-tuile-lavande/40 p-4 lg:sticky lg:top-4">
          <div>
            <h3 id={`${ids}-resultat`} className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-prune">
              Prix conseillé
            </h3>
            {r.advised ? (
              <>
                <p className="m-0 mt-1 flex flex-wrap items-baseline gap-2">
                  <span className="text-4xl font-semibold tabular-nums text-prune">{eur(r.advised.ttc)}</span>
                  <span className="text-sm font-semibold text-prune">TVAC</span>
                </p>
                <p className="m-0 text-sm text-encre-douce">
                  <span className="tabular-nums">{eur(r.advised.htva)}</span> HTVA · TVA {percent(e.vat_rate)} %
                </p>
                <p className="m-0 text-xs text-texte-discret">Arrondi aux 5 €.</p>
                {r.practice && (
                  <div className="mt-3 rounded-lg border border-prune/20 bg-white px-3 py-2">
                    <p className="m-0 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">Prix pratiqué</p>
                    <p className="m-0 mt-0.5 flex items-baseline gap-2">
                      <span className="text-2xl font-semibold tabular-nums text-encre">{eur(r.practice.ttc)}</span>
                      <span className="text-sm text-encre-douce">TVAC</span>
                    </p>
                    <p className="m-0 text-sm text-encre-douce">
                      <span className="tabular-nums">{eur(r.practice.htva)}</span> HTVA
                    </p>
                  </div>
                )}
              </>
            ) : (
              <p className="m-0 mt-1 text-sm text-encre-douce">Indique des coûts et un nombre de participant·es visé·es pour obtenir un prix.</p>
            )}
          </div>

          <dl className="m-0 flex flex-col gap-1.5 border-t border-prune/15 pt-3 text-sm">
            {(
              [
                ["Coûts de la session", eur(r.fixed)],
                ["Coûts par participant·e", eur(r.variables)],
                ["Coût de revient d'une place", r.placeCost === null ? "" : eur(r.placeCost)],
                [`Coût total (${r.participants} inscrit·es)`, r.totalCost === null ? "" : eur(r.totalCost)],
              ] as const
            ).map(([term, value]) => (
              <div key={term.slice(0, 12)} className="flex justify-between gap-3">
                <dt className="text-texte-discret">{term}</dt>
                <dd className="m-0 font-semibold tabular-nums text-encre">{value}</dd>
              </div>
            ))}
            <div className="grid grid-cols-[minmax(0,1fr)_auto] gap-x-3">
              <dt className="text-texte-discret">Seuil de rentabilité</dt>
              <dd className="m-0 text-right font-semibold tabular-nums text-encre">{textThreshold(r.threshold)}</dd>
              {r.retainedHtva !== null && (
                <dd className="col-span-2 m-0 mt-0.5 text-xs text-texte-discret">
                  {r.practice
                    ? `Au prix pratiqué de ${eur(r.retainedHtva)} HTVA.`
                    : `Au prix conseillé de ${eur(r.retainedHtva)} HTVA. Ce prix dépend du nombre visé : viser plus d'inscrit·es baisse le prix, il en faut alors davantage pour couvrir les coûts de la session.`}
                </dd>
              )}
            </div>
            <div className="flex justify-between gap-3">
              <dt className="text-texte-discret">Bénéfice attendu ({r.participants} inscrit·es)</dt>
              <dd className={`m-0 font-semibold tabular-nums ${r.profit !== null && r.profit < 0 ? "text-ton-erreur" : "text-encre"}`}>
                {r.profit === null ? "" : eur(r.profit)}
              </dd>
            </div>
            <div className="flex justify-between gap-3">
              <dt className="text-texte-discret">Marge réelle à ce prix</dt>
              <dd className="m-0 tabular-nums text-encre">
                {r.margin === null ? "" : `${r.margin.toLocaleString("fr-BE", { minimumFractionDigits: 1, maximumFractionDigits: 1 })} %`}
              </dd>
            </div>
            {c.shared_pot_rate !== null && (
              <div className="flex justify-between gap-3">
                <dt className="text-texte-discret">Dont pot commun ({percent(c.shared_pot_rate)} %)</dt>
                <dd className="m-0 tabular-nums text-encre">{r.potShared === null ? "" : eur(r.potShared)}</dd>
              </div>
            )}
          </dl>

          {!template && page.base && <p className="m-0 text-xs text-texte-discret">Prix actuel de la session : {eur(page.base.price_cents)}</p>}

          <div className="flex flex-col gap-2 border-t border-prune/15 pt-3">
            {!template && (
              <>
                <button type="submit" value="appliquer" aria-disabled={busy} aria-describedby={`${ids}-appliquer-aide`} className={`${mainClass} w-full`}>
                  Appliquer ce prix
                </button>
                <p id={`${ids}-appliquer-aide`} className={helpClass}>
                  Le prix pratiqué (ou, à défaut, le prix conseillé) devient le prix de base de la session, celui que paient les inscrit·es.
                </p>
              </>
            )}
            <button type="submit" value="enregistrer" aria-disabled={busy} className={`${template ? mainClass : secondaryClass} w-full`}>
              {template ? wording.save : "Enregistrer le calcul"}
            </button>
            <Done message={echo.ok} />
            <Refusal message={echo.refusal} />
          </div>
        </aside>
      </form>
    </Block>
  );
}
