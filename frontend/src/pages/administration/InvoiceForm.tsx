import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { CONTACT_FIELDS, searchContacts, refusalMessage, editSupplier, refusalOf, type ContactField, type Refusal } from "../../api/administration";
import {
  saveInvoice,
  readBuyer,
  readDeposits,
  refusalText,
  useInvoiceForm,
  type Buyer,
  type Deposit,
  type InvoiceRecord,
  type InvoiceForm as Data,
  type InvoiceInputRow,
  type InvoiceValues,
} from "../../api/administrationInvoices";
import { focus } from "../academy/AcademyLayout";
import { VatField } from "../../ui/VatField";
import { SearchedChoice } from "./SearchSelect";
import { Choice, afterRemoval, field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";

// Le brouillon d'une facture (v1 `administratio/invoices/_form`), dans le
// tiroir : objet, structure émettrice, client (liste avec recherche, et la
// fiche de facturation qu'on corrige sans quitter le formulaire), pôle, prix
// saisis HTVA ou TVAC, lignes (texte, séparateurs, acompte déduit), dates,
// référence du client et note. Les prix se tapent « 1 234,56 » : le serveur les
// lit strictement. Aucun total n'est calculé ici : la TVA, l'arrondi au cent et
// la numérotation restent ceux du serveur, qui les montre dans la fiche.

type Row = InvoiceInputRow & { key: string };

export function InvoiceForm({
  record_sheet: record,
  source,
  titleId,
  header: header,
  onSaved,
  onCancel,
}: {
  // null : une nouvelle facture.
  record_sheet: InvoiceRecord | null;
  source: { revenue: string | null; duplicate: string | null };
  titleId: string;
  header: ReactNode;
  onSaved: (id: number, created: boolean) => void;
  onCancel: () => void;
}) {
  const query = useInvoiceForm(record ? {} : source, true);
  const title = record ? (record.kind === "credit_note" ? "Modifier la note de crédit" : "Modifier le brouillon") : source.duplicate ? "Dupliquer une facture" : "Nouvelle facture";
  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
        <h2 id={titleId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {title}
        </h2>
        {header}
      </header>
      {query.data ? (
        <Fields
          key={`${record?.id ?? "nouvelle"}-${source.revenue}-${source.duplicate}`}
          record_sheet={record}
          data={query.data}
          initial={record ? record.field_values : query.data.field_values}
          initialBuyer={record ? record.purchaser : query.data.purchaser}
          revenue={record ? null : source.revenue}
          duplication={!record && !!source.duplicate}
          onSaved={onSaved}
          onCancel={onCancel}
        />
      ) : query.isError ? (
        <p role="alert" className="m-0 px-6 py-5">
          {refusalMessage(refusalOf(query.error), "Impossible de charger le formulaire.")}
        </p>
      ) : (
        <p role="status" className="m-0 px-6 py-5 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

const euroEntered = (cents: number) => (cents / 100).toFixed(2).replace(".", ",");

function Fields({
  record_sheet: record,
  data,
  initial,
  initialBuyer,
  revenue: revenue,
  duplication,
  onSaved,
  onCancel,
}: {
  record_sheet: InvoiceRecord | null;
  data: Data;
  initial: InvoiceValues;
  initialBuyer: Buyer | null;
  revenue: string | null;
  duplication: boolean;
  onSaved: (id: number, created: boolean) => void;
  onCancel: () => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const note = record?.kind === "credit_note";
  const counter = useRef(0);
  const [v, setV] = useState({
    title: initial.title,
    structure_id: initial.structure_id ?? data.structures[0]?.key ?? "",
    contact_id: initial.contact_id ?? "",
    contact: initial.contact,
    pole_id: initial.pole_id ?? "",
    issue_date: initial.issue_date ?? "",
    due_date: initial.due_date ?? "",
    buyer_reference: initial.buyer_reference,
    note: initial.note,
    prices_include_vat: initial.prices_include_vat,
  });
  const [rows, setRows] = useState<Row[]>(() => initial.rows.map((l, i) => ({ ...l, key: `l${l.id ?? `n${i}`}` })));
  const [buyer, setBuyer] = useState<Buyer | null>(initialBuyer);
  const [sending, setSending] = useState(false);
  const [refusal, setRefusal] = useState<Refusal | null>(null);
  const [text, setText] = useState<string | null>(null);
  const alert = useRef<HTMLDivElement>(null);
  const [aim, setAim] = useState<string | null>(null);
  const first = useRef<HTMLInputElement>(null);
  useEffect(() => {
    first.current?.focus();
  }, []);
  useEffect(() => {
    if (refusal || text) alert.current?.focus();
  }, [refusal, text]);
  useEffect(() => {
    if (!aim) return;
    document.querySelector<HTMLElement>(`[data-line-item="${aim}"] [data-field]`)?.focus();
    setAim(null);
  }, [aim]);

  const invalid = (...keys: string[]) => keys.some((c) => (refusal?.fields?.[c]?.length ?? 0) > 0);
  const aria = (...keys: string[]) => (invalid(...keys) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});
  const visible = rows.filter((l) => !l._destroy);

  const change = (key: string, x: Partial<InvoiceInputRow>) => setRows((ls) => ls.map((l) => (l.key === key ? { ...l, ...x } : l)));
  const add = (l: Omit<Row, "key">) => {
    const key = `n${counter.current++}`;
    setRows((ls) => [...ls, { ...l, key: key }]);
    setAim(key);
  };
  const remove = (l: Row) => setRows((ls) => (l.id ? ls.map((x) => (x.key === l.key ? { ...x, _destroy: true } : x)) : ls.filter((x) => x.key !== l.key)));
  const move = (key: string, direction: -1 | 1) =>
    setRows((ls) => {
      const vis = ls.filter((l) => !l._destroy);
      const i = vis.findIndex((l) => l.key === key);
      const j = i + direction;
      if (i < 0 || j < 0 || j >= vis.length) return ls;
      const a = ls.indexOf(vis[i]!);
      const b = ls.indexOf(vis[j]!);
      const copy = [...ls];
      [copy[a], copy[b]] = [copy[b]!, copy[a]!];
      return copy;
    });

  const chooseClient = (key: string, label: string | null) => {
    setV((x) => ({ ...x, contact_id: key, contact: label }));
    setBuyer(null);
    if (key) readBuyer(key).then(setBuyer, () => setBuyer(null));
  };

  const save = (ev: FormEvent) => {
    ev.preventDefault();
    if (sending) return;
    setSending(true);
    setRefusal(null);
    setText(null);
    const body: Record<string, unknown> = {
      title: v.title,
      issue_date: v.issue_date,
      buyer_reference: v.buyer_reference,
      note: v.note,
      prices_include_vat: v.prices_include_vat,
      lines: rows
        .filter((l) => l.id || !l._destroy)
        .map((l, position) => ({
          id: l.id ?? undefined,
          kind: l.kind,
          description: l.description,
          quantity: l.kind === "advance" ? "1" : l.quantity,
          unit_price_euros: l.unit_price_euros,
          vat_rate: l.vat_rate,
          advance_revenue_id: l.advance_revenue_id || undefined,
          position,
          _destroy: l._destroy || undefined,
        })),
    };
    if (!note) {
      Object.assign(body, { structure_id: v.structure_id, contact_id: v.contact_id, pole_id: v.pole_id, due_date: v.due_date });
    }
    if (revenue) body.from_revenue_id = revenue;
    saveInvoice(record?.id ?? null, body).then(
      (f) => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        onSaved(f.id, !record);
      },
      (e) => {
        setSending(false);
        const r = refusalOf(e);
        setRefusal(r);
        setText(refusalText(e, "L'enregistrement n'a pas abouti. Réessaie."));
      },
    );
  };

  const section = "m-0 flex flex-col gap-3 border-0 p-0";
  const caption = "mb-1 p-0 text-sm font-black text-encre";

  return (
    <form onSubmit={save} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-facture">
      {text && (
        <div id={`${uid}-refus`} ref={alert} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {text}
        </div>
      )}
      {revenue && initial.revenue && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-prune" data-testid="indice-recette">
          <strong>Recette : {initial.revenue}.</strong> Cette facture justifie une recette déjà en compta : à l'émission, son PDF s'y attache et ses montants ne bougent pas.
        </p>
      )}
      {duplication && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-prune" data-testid="indice-duplication">
          Le client, l'objet et les lignes (prix compris) sont repris : adapte ce qui change. Le numéro et les dates seront posés à l'émission ; une nouvelle recette suivra.
        </p>
      )}
      {note && record?.credited_invoice && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-prune" data-testid="indice-credit">
          <strong>Annule la facture : {record.credited_invoice.label}.</strong>
          {record.creditable_cents !== null && record.creditable_cents !== undefined ? ` Reste à créditer : ${(record.creditable_cents / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR" })}.` : ""}
        </p>
      )}

      <fieldset className={section}>
        <legend className={caption}>Facture</legend>
        <label className={labelClass}>
          Objet
          <input
            ref={first}
            value={v.title}
            onChange={(e) => setV({ ...v, title: e.target.value })}
            placeholder="Conception de votre jardin-forêt : acompte de 50 %"
            required
            className={fieldClass}
            {...aria("title")}
          />
        </label>
        {!note && (
          <>
            <Choice label="Émise par" value={v.structure_id} options={data.structures} onChange={(x) => setV({ ...v, structure_id: x })} />
            <div className={labelClass}>
              <span aria-hidden="true">Client</span>
              <SearchedChoice value={v.contact_id} chosenLabel={v.contact} search={searchContacts} empty="Aucun client" label="Client" onChoose={chooseClient} testId="choix-client" />
            </div>
            {v.contact_id && <ClientRecord purchaser={buyer} onChange={setBuyer} />}
            <Choice label="Pôle" value={v.pole_id} options={data.poles} empty="Aucun" onChange={(x) => setV({ ...v, pole_id: x })} />
          </>
        )}
      </fieldset>

      <fieldset className={section}>
        <legend className={caption}>Lignes</legend>
        <div role="radiogroup" aria-label="Prix saisis" className="flex flex-wrap items-center gap-2 text-xs font-bold text-texte-discret">
          <span aria-hidden="true">Prix saisis</span>
          {(
            [
              [false, "HTVA", "Le prix unitaire est hors TVA ; la TVA s'ajoute par taux."],
              [true, "TVAC", "Le prix unitaire est TVA comprise : le total TVAC reste au cent près (un kit à 49 € fait 49,00 €)."],
            ] as const
          ).map(([value, label, help]) => (
            <label key={label} title={help} className="inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/10 px-3 text-sm text-encre has-[:checked]:border-prune has-[:checked]:font-bold">
              <input type="radio" name={`${uid}-prix`} checked={v.prices_include_vat === value} onChange={() => setV({ ...v, prices_include_vat: value })} className="h-4 w-4 accent-prune" />
              {label}
            </label>
          ))}
        </div>

        {visible.length === 0 && <p className="m-0 text-sm text-encre-douce">Aucune ligne. Ajoute une ligne, un séparateur ou un acompte déduit.</p>}
        {rows.map((l) => {
          if (l._destroy) return null;
          const n = visible.indexOf(l) + 1;
          const sfx = visible.length > 1 ? `, ligne ${n}` : "";
          return (
            <div key={l.key} data-line="" data-line-item={l.key} className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_1fr]" data-testid={`ligne-${l.kind}`}>
              {l.kind === "section" ? (
                <label className={`${labelClass} sm:col-span-3`}>
                  Titre de la section{sfx}
                  <input data-field="" value={l.description} onChange={(e) => change(l.key, { description: e.target.value })} placeholder="Plantation de printemps" className={fieldClass} />
                </label>
              ) : (
                <>
                  <label className={`${labelClass} sm:col-span-3`}>
                    {l.kind === "advance" ? `Acompte déjà facturé${sfx}` : `Description${sfx}`}
                    <input
                      data-field=""
                      value={l.description}
                      onChange={(e) => change(l.key, { description: e.target.value })}
                      placeholder={l.kind === "advance" ? "Acompte déjà facturé : facture n° … du …" : ""}
                      className={fieldClass}
                      {...aria("lines.description", "lines_attributes.description")}
                    />
                  </label>
                  {l.kind === "item" && (
                    <label className={labelClass}>
                      Quantité{sfx}
                      <input inputMode="decimal" autoComplete="off" value={l.quantity} onChange={(e) => change(l.key, { quantity: e.target.value })} className={`${fieldClass} text-right tabular-nums`} {...aria("lines.quantity")} />
                    </label>
                  )}
                  <label className={`${labelClass} ${l.kind === "advance" ? "sm:col-start-2" : ""}`}>
                    {l.kind === "advance" ? `Montant de l'acompte retranché${sfx}` : `${v.prices_include_vat ? "Prix unitaire TVAC" : "Prix unitaire HT"}${sfx}`}
                    <input
                      inputMode="decimal"
                      autoComplete="off"
                      placeholder="0,00"
                      value={l.unit_price_euros}
                      onChange={(e) => change(l.key, { unit_price_euros: e.target.value })}
                      className={`${fieldClass} text-right tabular-nums`}
                      {...aria("lines.unit_price_euros", "lines.unit_price_cents", "lines_attributes.unit_price_euros")}
                    />
                  </label>
                  <Choice label={`TVA${sfx}`} value={l.vat_rate} options={data.rate} onChange={(x) => change(l.key, { vat_rate: x })} />
                </>
              )}
              <div className="flex flex-wrap items-center gap-2 sm:col-span-3">
                <button type="button" onClick={() => move(l.key, -1)} disabled={visible[0] === l} className={`${secondaryClass} disabled:opacity-40`}>
                  Monter<span className="sr-only"> la ligne {n}</span>
                </button>
                <button type="button" onClick={() => move(l.key, 1)} disabled={visible[visible.length - 1] === l} className={`${secondaryClass} disabled:opacity-40`}>
                  Descendre<span className="sr-only"> la ligne {n}</span>
                </button>
                <button type="button" onClick={(ev) => afterRemoval(ev.currentTarget, () => remove(l))} className={secondaryClass}>
                  {l.kind === "section" ? "Retirer le séparateur" : l.kind === "advance" ? "Retirer l'acompte" : "Retirer la ligne"}
                  <span className="sr-only"> {n}</span>
                </button>
              </div>
            </div>
          );
        })}

        <div className="flex flex-wrap items-center gap-2">
          <button type="button" data-add="" onClick={() => add({ id: null, kind: "item", description: "", quantity: "1", unit_price_euros: "", vat_rate: data.default_rate })} className={secondaryClass}>
            Ajouter une ligne
          </button>
          <button type="button" onClick={() => add({ id: null, kind: "section", description: "", quantity: "1", unit_price_euros: "", vat_rate: data.default_rate })} className={secondaryClass} title="Un titre de section, sans montant, pour regrouper les lignes qui suivent.">
            Ajouter un séparateur
          </button>
        </div>
        {!note && (
          <Deposits
            contactId={v.contact_id}
            includesVat={v.prices_include_vat}
            invoiceId={record?.id ?? null}
            already={rows.filter((l) => !l._destroy && l.kind === "advance").map((l) => l.advance_revenue_id).filter(Boolean) as string[]}
            onAdd={(a) =>
              a.lines.forEach((l) =>
                add({ id: null, kind: "advance", description: l.description, quantity: "1", unit_price_euros: euroEntered(l.unit_price_cents), vat_rate: String(l.vat_rate), advance_revenue_id: String(l.advance_revenue_id) }),
              )
            }
            onManual={() => add({ id: null, kind: "advance", description: "", quantity: "1", unit_price_euros: "", vat_rate: data.default_rate })}
          />
        )}
      </fieldset>

      <fieldset className={`${section} sm:grid sm:grid-cols-2`}>
        <legend className={caption}>Dates et références</legend>
        <label className={labelClass}>
          Date de la facture
          <input type="date" value={v.issue_date} onChange={(e) => setV({ ...v, issue_date: e.target.value })} className={fieldClass} {...aria("issue_date")} />
          <span className="font-normal text-encre-douce">Vide : le jour de l'émission.</span>
        </label>
        {!note && (
          <label className={labelClass}>
            Échéance
            <input type="date" value={v.due_date} onChange={(e) => setV({ ...v, due_date: e.target.value })} className={fieldClass} {...aria("due_date")} />
            <span className="font-normal text-encre-douce">Vide : 30 jours après la facture.</span>
          </label>
        )}
        <label className={`${labelClass} sm:col-span-2`}>
          Référence du client
          <input value={v.buyer_reference} onChange={(e) => setV({ ...v, buyer_reference: e.target.value })} className={fieldClass} />
          <span className="font-normal text-encre-douce">Le bon de commande ou la référence que le client demande de citer.</span>
        </label>
        <label className={`${labelClass} sm:col-span-2`}>
          Note sur la facture
          <textarea value={v.note} onChange={(e) => setV({ ...v, note: e.target.value })} rows={2} className={`${fieldClass} py-2`} />
        </label>
      </fieldset>

      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={sending || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {sending ? "Enregistrement…" : "Enregistrer le brouillon"}
        </button>
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// ── Le client : ce que sa fiche dit pour la facture, et sa correction ────────

const CONTACT_LABELS: Record<ContactField, string> = {
  organisation_name: "Organisation",
  first_name: "Prénom",
  last_name: "Nom",
  vat_number: "N° d'entreprise ou de TVA",
  email: "Courriel",
  street: "Rue et numéro",
  postal_code: "Code postal",
  city: "Ville",
  country: "Pays",
};

function ClientRecord({ purchaser: buyer, onChange }: { purchaser: Buyer | null; onChange: (a: Buyer) => void }) {
  const [editing, setEditing] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  if (!buyer) {
    return (
      <p role="status" className="m-0 text-sm text-texte-discret">
        Chargement de la fiche du client…
      </p>
    );
  }
  const okAddress = buyer.complete_address || !buyer.address_required;
  const address = buyer.complete_address
    ? [buyer.street, [buyer.postal_code, buyer.city].filter(Boolean).join(" ")].filter(Boolean).join(", ")
    : buyer.address_required
      ? "incomplète : nécessaire pour émettre"
      : "aucune : facultative pour un particulier";
  const rows: [string, boolean, string][] = [
    ["TVA", !!buyer.vat_number, buyer.vat_number || "pas de n° de TVA : la facture partira par courriel depuis My Semisto"],
    ["Adresse", okAddress, address],
    ["Courriel", !!buyer.email, buyer.email || "aucun : nécessaire pour un envoi par courriel"],
  ];
  return (
    <div className="flex flex-col gap-2 rounded-xl bg-fond-vide px-3 py-2.5 text-sm" data-testid="fiche-client">
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {rows.map(([name, ok, text]) => (
          <li key={name} className={`flex flex-wrap items-baseline gap-2 ${ok ? "text-encre" : "text-warning-800"}`} data-ok={ok}>
            <span aria-hidden="true">{ok ? "✓" : "⚠"}</span>
            <span className="text-xs text-encre-douce">{name}</span>
            <span className="min-w-0 break-words">{text}</span>
            <span className="sr-only">{ok ? " (renseigné)" : " (à compléter)"}</span>
          </li>
        ))}
      </ul>
      {editing ? (
        <ClientEditing
          purchaser={buyer}
          onClosed={(update) => {
            setEditing(false);
            if (update) onChange(update);
            requestAnimationFrame(() => trigger.current?.focus());
          }}
        />
      ) : (
        <button ref={trigger} type="button" onClick={() => setEditing(true)} className={`${secondaryClass} self-start`}>
          Modifier la fiche du client
        </button>
      )}
    </div>
  );
}

function ClientEditing({ purchaser: buyer, onClosed }: { purchaser: Buyer; onClosed: (update: Buyer | null) => void }) {
  const client = useQueryClient();
  const [values, setValues] = useState<Record<ContactField, string>>(() =>
    Object.fromEntries(CONTACT_FIELDS.map((c) => [c, String(buyer[c as keyof Buyer] ?? "")])) as Record<ContactField, string>,
  );
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [invalid, setInvalid] = useState<Record<string, string[]>>({});
  const errorId = useId();
  const first = useRef<HTMLInputElement>(null);
  const alert = useRef<HTMLDivElement>(null);
  useEffect(() => first.current?.focus(), []);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);
  const set = (key: ContactField, value: string) => setValues((before) => ({ ...before, [key]: value }));
  // Une personne (ni organisation, mais un prénom ou un nom) : le registre ne lui pose pas de nom d'entreprise.
  const person = values.organisation_name.trim() === "" && (values.first_name.trim() !== "" || values.last_name.trim() !== "");
  const save = (e?: FormEvent) => {
    // Un formulaire dans le formulaire de la facture : l'événement ne remonte pas.
    e?.preventDefault();
    e?.stopPropagation();
    if (sending) return;
    setSending(true);
    setError(null);
    setInvalid({});
    editSupplier(buyer.id, values).then(
      () => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        readBuyer(String(buyer.id)).then(
          (a) => onClosed(a),
          () => onClosed(null),
        );
      },
      (err) => {
        setSending(false);
        const r = refusalOf(err);
        setInvalid(r.fields ?? {});
        setError(refusalMessage(r, "La fiche n'a pas pu être enregistrée."));
      },
    );
  };
  return (
    // Ni <form> imbriqué ni envoi de la facture : un groupe, et un bouton qui enregistre la fiche.
    <div role="group" aria-label="Fiche du client" className="flex flex-col gap-2" data-testid="edition-client">
      {error && (
        <div ref={alert} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-3 py-2 text-sm font-bold text-ton-erreur focus:outline-none">
          {error}
        </div>
      )}
      {CONTACT_FIELDS.map((c, i) => {
        const messages = invalid[c];
        // Le n° de TVA se contrôle à la saisie et va chercher le nom, l'adresse et Peppol au registre (v1 `numero-tva` + `vat-lookup`).
        if (c === "vat_number")
          return (
            <VatField
              key={c}
              v={values}
              set={set}
              errors={invalid}
              person={person}
              base="/my/administration"
              label={CONTACT_LABELS[c]}
              help="Le registre TVA européen remplit seulement les champs vides ; ce que tu as saisi reste."
              classeField={fieldClass}
              onEntry={save}
            />
          );
        return (
          <label key={c} className={labelClass}>
            {CONTACT_LABELS[c]}
            <input
              ref={i === 0 ? first : undefined}
              value={values[c]}
              onChange={(e) => setValues({ ...values, [c]: e.target.value })}
              onKeyDown={(e) => {
                if (e.key === "Enter") save(e as unknown as FormEvent);
              }}
              aria-invalid={messages?.length ? true : undefined}
              aria-describedby={messages?.length ? `${errorId}-${c}` : undefined}
              className={fieldClass}
            />
            {messages?.length ? (
              <span id={`${errorId}-${c}`} className="font-normal text-alerte">
                {messages.join(" ")}
              </span>
            ) : null}
          </label>
        );
      })}
      <p className="m-0 text-xs text-encre-douce">Le n° d'entreprise sert d'adresse Peppol ; vide pour un particulier. Le courriel reçoit la facture quand le client n'est pas sur Peppol.</p>
      <div className="flex gap-2">
        <button type="button" onClick={(e) => save(e as unknown as FormEvent)} aria-disabled={sending || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white ${focus}`}>
          {sending ? "Enregistrement…" : "Enregistrer la fiche"}
        </button>
        <button type="button" onClick={() => onClosed(null)} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </div>
  );
}

// ── Déduire un acompte ───────────────────────────────────────────────────────

function Deposits({
  contactId,
  includesVat,
  invoiceId,
  already,
  onAdd,
  onManual,
}: {
  contactId: string;
  includesVat: boolean;
  invoiceId: number | null;
  already: string[];
  onAdd: (a: Deposit) => void;
  onManual: () => void;
}) {
  const [open, setOpen] = useState(false);
  const [list, setList] = useState<Deposit[] | null>(null);
  const [error, setError] = useState(false);
  const [q, setQ] = useState("");
  const id = useId();
  const trigger = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!open || !contactId) return;
    setList(null);
    setError(false);
    const ctl = new AbortController();
    readDeposits(contactId, includesVat, invoiceId, ctl.signal).then(setList, (e) => {
      if (!ctl.signal.aborted) setError(!!e);
    });
    return () => ctl.abort();
  }, [open, contactId, includesVat, invoiceId]);

  const filter = (list ?? []).filter((a) => !q.trim() || a.name.toLocaleLowerCase("fr").includes(q.trim().toLocaleLowerCase("fr")));
  const close = () => {
    setOpen(false);
    requestAnimationFrame(() => trigger.current?.focus());
  };
  return (
    <div className="flex flex-col gap-2">
      <button
        ref={trigger}
        type="button"
        aria-expanded={open}
        aria-controls={id}
        onClick={() => setOpen((o) => !o)}
        className={`${secondaryClass} self-start`}
        title="Retrancher un acompte déjà facturé : la TVA de cette facture ne porte plus que sur le solde."
      >
        Déduire un acompte
      </button>
      {open && (
        <div id={id} role="group" aria-label="Quel acompte déduire ?" className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-white p-3" data-testid="panneau-acomptes">
          <p className="m-0 text-xs text-encre-douce">Les recettes déjà enregistrées pour ce client (facture d'acompte, paiement). Le montant est retranché à son taux de TVA.</p>
          {!contactId ? (
            <p className="m-0 text-sm text-encre-douce">Choisis d'abord le client de la facture.</p>
          ) : error ? (
            <p role="alert" className="m-0 text-sm text-alerte">
              Impossible de charger les acomptes.
            </p>
          ) : list === null ? (
            <p role="status" className="m-0 text-sm text-texte-discret">
              Chargement…
            </p>
          ) : (
            <>
              <label className={labelClass}>
                Rechercher une recette
                <input type="search" value={q} onChange={(e) => setQ(e.target.value)} className={fieldClass} />
              </label>
              {filter.length === 0 ? (
                <p className="m-0 text-sm text-encre-douce">Aucune recette trouvée pour ce client.</p>
              ) : (
                <ul className="m-0 flex max-h-64 list-none flex-col divide-y divide-encre/7 overflow-y-auto p-0">
                  {filter.map((a) => {
                    const takeover = a.lines.some((l) => already.includes(String(l.advance_revenue_id)));
                    return (
                      <li key={a.id} className="flex flex-wrap items-center justify-between gap-2 py-1">
                        <span className="min-w-0 break-words text-sm">
                          {a.name}
                          <span className="block text-xs text-encre-douce">
                            {a.date ? new Date(a.date).toLocaleDateString("fr-BE") : ""} · {(a.total_incl_vat_cents / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR" })}
                          </span>
                        </span>
                        <button
                          type="button"
                          disabled={takeover || a.lines.length === 0}
                          onClick={() => {
                            onAdd(a);
                            close();
                          }}
                          className={`${secondaryClass} disabled:opacity-40`}
                        >
                          Déduire<span className="sr-only"> « {a.name} »</span>
                        </button>
                      </li>
                    );
                  })}
                </ul>
              )}
            </>
          )}
          <button
            type="button"
            onClick={() => {
              onManual();
              close();
            }}
            className={`${secondaryClass} self-start`}
          >
            Saisir l'acompte à la main
          </button>
        </div>
      )}
    </div>
  );
}
