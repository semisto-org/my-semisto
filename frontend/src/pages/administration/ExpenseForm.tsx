import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import {
  searchContacts, createContact,
  searchProjects,
  saveExpense,
  refusalMessage,
  transactionRefusalMessage,
  reconciliationRefusalMessage,
  reconcileRecord,
  refusalOf,
  removeReceipt,
  useExpenseForm,
  type ExpenseRecord,
  type InputRow,
  type Refusal,
  type ExpenseValues,
  type InputAllocation,
} from "../../api/administration";
import { sendFile } from "../../api/directUpload";
import { focus } from "../academy/AcademyLayout";
import { DocumentEditor } from "../messaging/RichEditor";
import { SearchedChoice } from "./SearchSelect";
import { PlannedCostQuestion } from "./PlannedCostQuestion";

// Le formulaire d'une dépense dans le tiroir (v1 `administratio/expenses/_form`) :
// Nouvelle dépense, Modifier, Dupliquer (la copie part des champs qui se
// répètent, montants vides). Le montant se saisit HT ou TVA comprise, en texte
// (« 1 234,56 », « 12.345,67 ») ; les lignes multi-taux, la ventilation par
// projet et les justificatifs suivent. Rien ne part avant « Enregistrer ».

export const field = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-encre ${focus}`;
export const labelClass = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
export const secondary = `inline-flex min-h-11 items-center rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`;

export function ExpenseForm({
  id,
  dupliquer: duplicate,
  depuis: from = null,
  titleId,
  entete: header,
  onSaved,
  onCancel,
}: {
  id: number | null;
  dupliquer: number | null;
  // Le mouvement dont on crée la dépense (Rapprochement) : la pièce s'y rapproche à l'enregistrement.
  depuis?: number | null;
  titleId: string;
  entete: ReactNode;
  onSaved: (record: ExpenseRecord, created: boolean, reconciliation?: Reconciled) => void;
  onCancel: () => void;
}) {
  const query = useExpenseForm({ id, dupliquer: duplicate, depuis: from });
  const title = id ? "Modifier la dépense" : duplicate ? "Dupliquer la dépense" : from ? "Nouvelle dépense depuis un mouvement" : "Nouvelle dépense";
  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
        <h2 id={titleId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {title}
        </h2>
        {header}
      </header>
      {query.data ? (
        <Fields key={`${id}-${duplicate}-${from}`} id={id} depuis={id || duplicate ? null : from} initial={query.data.valeurs} options={query.data.options} onSaved={onSaved} onCancel={onCancel} />
      ) : query.isError ? (
        <p role="alert" className="m-0 px-6 py-5">
          {transactionRefusalMessage(refusalOf(query.error), "Impossible de charger le formulaire.")}
        </p>
      ) : (
        <p role="status" className="m-0 px-6 py-5 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

type Options = NonNullable<ReturnType<typeof useExpenseForm>["data"]>["options"];

// Le sort du rapprochement quand la pièce naît d'un mouvement.
export type Reconciled = { fait: true } | { fait: false; message: string };

function Fields({
  id,
  depuis: from,
  initial,
  options,
  onSaved,
  onCancel,
}: {
  id: number | null;
  depuis: number | null;
  initial: ExpenseValues;
  options: Options;
  onSaved: (record: ExpenseRecord, created: boolean, reconciliation?: Reconciled) => void;
  onCancel: () => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const [v, setV] = useState<ExpenseValues>(initial);
  const [files, setFiles] = useState<File[]>([]);
  const [sending, setSending] = useState(false);
  const [refusal, setRefusal] = useState<Refusal | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const alert = useRef<HTMLDivElement>(null);
  const first = useRef<HTMLInputElement>(null);
  const set = <K extends keyof ExpenseValues>(key: K, value: ExpenseValues[K]) => setV((x) => ({ ...x, [key]: value }));

  useEffect(() => {
    if (!initial.verrouillee) first.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (refusal) alert.current?.focus();
  }, [refusal]);

  const invalid = (...keys: string[]) => keys.some((c) => (refusal?.champs?.[c]?.length ?? 0) > 0);
  const aria = (...keys: string[]) => (invalid(...keys) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setRefusal(null);
    try {
      const documents = [];
      for (const f of files) documents.push(await sendFile(f, { hubId: null }));
      const body: Record<string, unknown> = {
        name: v.name,
        structure_id: v.structure_id,
        status: v.status,
        supplier: v.supplier,
        supplier_contact_id: v.supplier_contact_id,
        vat_included: v.vat_included,
        amount_euros: v.amount_euros,
        vat_rate: v.vat_rate,
        billing_zone: v.billing_zone,
        eu_vat_rate: v.eu_vat_rate,
        supply_nature: v.supply_nature,
        expense_type: v.expense_type,
        category: v.category,
        pole_ids: v.pole_ids.length ? v.pole_ids : [""],
        payment_type: v.payment_type,
        invoice_date: v.invoice_date ?? "",
        payment_date: v.payment_date ?? "",
        reimbursed: v.reimbursed,
        lines_attributes: v.lines.filter((l) => l.id || !l._destroy).map(({ id: lid, label, amount_euros, vat_rate, _destroy }) => ({ id: lid ?? undefined, label, amount_euros, vat_rate, _destroy: _destroy || undefined })),
        allocations_attributes: v.allocations.filter((a) => a.id || !a._destroy).map(({ id: aid, project_id, amount_euros, note, budget_line_id, budget_line_settled, _destroy }) => ({
          id: aid ?? undefined, project_id, amount_euros, note, budget_line_id: budget_line_id ?? "", budget_line_settled: budget_line_settled ?? true, _destroy: _destroy || undefined,
        })),
      };
      if (v.notes_editable !== false && v.notes_html !== initial.notes_html) body.notes_html = v.notes_html;
      if (documents.length) body.documents = documents;
      const record = await saveExpense(id, body);
      // Née d'un mouvement : la pièce s'y rapproche tout de suite. Si le rapprochement
      // est refusé, la dépense existe : on le dit, sans la recréer.
      let reconciliation: Reconciled | undefined;
      if (from && id === null) {
        try {
          await reconcileRecord(from, "Expense", record.id);
          reconciliation = { fait: true };
        } catch (err) {
          reconciliation = { fait: false, message: reconciliationRefusalMessage(refusalOf(err)) };
        }
      }
      client.invalidateQueries({ queryKey: ["administratif"] });
      client.invalidateQueries({ queryKey: ["academy"] });
      onSaved(record, id === null, reconciliation);
    } catch (err) {
      setSending(false);
      setRefusal(refusalOf(err));
    }
  };

  const remove = (attachmentId: number, name: string, button: HTMLElement) => {
    if (!id) return;
    removeReceipt(id, attachmentId).then(
      () => {
        afterRemoval(button);
        set(
          "justificatifs",
          v.justificatifs.filter((j) => j.id !== attachmentId),
        );
        client.invalidateQueries({ queryKey: ["administratif"] });
        setAnnouncement(`${name} retiré. Le fichier reste lisible depuis le journal de la pièce.`);
      },
      (err) => setRefusal(refusalOf(err)),
    );
  };

  const rows = v.lines.filter((l) => !l._destroy);
  const allocations = v.allocations.filter((a) => !a._destroy);
  const changeRow = (i: number, row: Partial<InputRow>) => set("lines", v.lines.map((l, j) => (j === i ? { ...l, ...row } : l)));
  // Une rangée retirée reste dans la liste, marquée `_destroy` (Rails ne crée
  // pas une rangée neuve ainsi marquée) : les autres gardent leur clé, et le
  // focus peut passer à la voisine.
  const removeRow = (i: number) => set("lines", v.lines.map((l, j) => (j === i ? { ...l, _destroy: true } : l)));
  const changeAllocation = (i: number, a: Partial<InputAllocation>) => set("allocations", v.allocations.map((x, j) => (j === i ? { ...x, ...a } : x)));
  const removeAllocation = (i: number) => set("allocations", v.allocations.map((x, j) => (j === i ? { ...x, _destroy: true } : x)));

  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-depense">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {initial.verrouillee && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention">
          Cette pièce est dans un exercice clôturé : seuls le suivi du paiement et l'affectation (pôles, projets) se modifient encore.
        </p>
      )}
      {from && (
        <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="depuis-mouvement">
          La dépense part des libellés, de la date et du montant du mouvement ; elle y sera rapprochée à l'enregistrement.
        </p>
      )}
      {refusal && (
        <div id={`${uid}-refus`} ref={alert} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {refusalMessage(refusal)}
        </div>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        <label className={`${labelClass} sm:col-span-2`}>
          Objet
          <input ref={first} required value={v.name} onChange={(e) => set("name", e.target.value)} className={field} {...aria("name")} />
        </label>
        {options.structures.length > 1 && (
          <label className={labelClass}>
            Structure
            <select value={v.structure_id} onChange={(e) => set("structure_id", e.target.value)} className={field} {...aria("structure", "structure_id")}>
              {options.structures.map((o) => (
                <option key={o.cle} value={o.cle}>
                  {o.libelle}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={labelClass}>
          Statut
          <select value={v.status} onChange={(e) => set("status", e.target.value)} className={field} {...aria("status")}>
            {options.statuts.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          Fournisseur (nom affiché)
          <input value={v.supplier} onChange={(e) => set("supplier", e.target.value)} className={field} />
        </label>
        <label className={labelClass}>
          Contact fournisseur
          <SearchedChoice
            valeur={v.supplier_contact_id}
            libelle={v.supplier_contact}
            search={searchContacts}
            creer={createContact}
            vide="Aucun contact"
            etiquette="Contact fournisseur"
            invalid={invalid("supplier_contact")}
            describedBy={invalid("supplier_contact") ? `${uid}-refus` : undefined}
            onChoose={(key, label) => {
              set("supplier_contact_id", key);
              set("supplier_contact", label);
            }}
          />
        </label>
      </div>

      <fieldset className="m-0 grid gap-4 border-0 p-0 sm:grid-cols-2">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Montant</legend>
        <div className="flex flex-col gap-1 sm:col-span-2">
          <span className="text-xs font-bold text-texte-discret" id={`${uid}-mode`}>
            Le montant saisi est
          </span>
          <div role="radiogroup" aria-labelledby={`${uid}-mode`} className="flex flex-wrap gap-2">
            {[
              [false, "Hors TVA"],
              [true, "TVA comprise"],
            ].map(([value, label]) => (
              <label key={String(value)} className="inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/10 px-3 text-sm text-encre has-[:checked]:border-prune has-[:checked]:font-bold">
                <input type="radio" name={`${uid}-tvac`} checked={v.vat_included === value} onChange={() => set("vat_included", value as boolean)} className="h-4 w-4 accent-prune" />
                {label as string}
              </label>
            ))}
          </div>
        </div>
        <label className={labelClass}>
          Montant, en euros
          <input
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="0,00"
            value={v.amount_euros}
            onChange={(e) => set("amount_euros", e.target.value)}
            disabled={rows.length > 0}
            className={`${field} tabular-nums disabled:bg-fond-vide disabled:text-texte-discret`}
            {...aria("amount_euros", "amount_excl_vat_euros")}
          />
          {rows.length > 0 && <span className="font-normal text-texte-discret">Avec des lignes, ce sont elles qui font le montant.</span>}
        </label>
        <Choice libelle="Taux de TVA" valeur={v.vat_rate} options={options.taux} onChange={(x) => set("vat_rate", x)} />
        <Choice libelle="Zone de facturation" valeur={v.billing_zone} options={options.zones} onChange={(x) => set("billing_zone", x)} />
        <Choice libelle="TVA à autoliquider" valeur={v.eu_vat_rate} options={options.taux_autoliquidation} onChange={(x) => set("eu_vat_rate", x)} />
        <Choice libelle="Nature de l'achat" valeur={v.supply_nature} options={options.natures} onChange={(x) => set("supply_nature", x)} />
      </fieldset>

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Lignes à plusieurs taux</legend>
        {rows.length === 0 && <p className="m-0 text-sm text-encre-douce">Une seule ligne : le montant et le taux ci-dessus.</p>}
        {v.lines.map((l, i) =>
          l._destroy ? null : (
            <div key={l.id ?? `n${i}`} data-line="" className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_1fr_auto]">
              <label className={labelClass}>
                Libellé de la ligne
                <input value={l.label} onChange={(e) => changeRow(i, { label: e.target.value })} className={field} />
              </label>
              <label className={labelClass}>
                Montant HT
                <input type="text" inputMode="decimal" autoComplete="off" value={l.amount_euros} onChange={(e) => changeRow(i, { amount_euros: e.target.value })} className={`${field} tabular-nums`} />
              </label>
              <Choice libelle="Taux" valeur={l.vat_rate} options={options.taux} onChange={(x) => changeRow(i, { vat_rate: x })} />
              <button type="button" onClick={(e) => afterRemoval(e.currentTarget, () => removeRow(i))} className={`${secondary} self-end`}>
                Retirer<span className="sr-only"> la ligne {l.label || i + 1}</span>
              </button>
            </div>
          ),
        )}
        <button type="button" data-add="" onClick={() => set("lines", [...v.lines, { id: null, label: "", amount_euros: "", vat_rate: v.vat_rate }])} className={`${secondary} self-start`}>
          Ajouter une ligne
        </button>
      </fieldset>

      <div className="grid gap-4 sm:grid-cols-2">
        <Choice libelle="Type de dépense" valeur={v.expense_type} options={options.types} onChange={(x) => set("expense_type", x)} />
        <label className={labelClass}>
          Catégorie
          <input value={v.category} onChange={(e) => set("category", e.target.value)} list={`${uid}-categories`} autoComplete="off" className={field} />
          <datalist id={`${uid}-categories`}>
            {options.categories.map((c) => (
              <option key={c} value={c} />
            ))}
          </datalist>
        </label>
      </div>

      {options.poles.length > 0 && (
        <fieldset className="m-0 border-0 p-0">
          <legend className="mb-1 p-0 text-sm font-black text-encre">Pôles</legend>
          <div className="flex flex-wrap gap-x-4">
            {options.poles.map((p) => {
              const checkmark = v.pole_ids.includes(p.cle);
              return (
                <label key={p.cle} className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
                  <input
                    type="checkbox"
                    checked={checkmark}
                    onChange={() => set("pole_ids", checkmark ? v.pole_ids.filter((x) => x !== p.cle) : [...v.pole_ids, p.cle])}
                    className="h-5 w-5 accent-prune"
                  />
                  {p.libelle}
                </label>
              );
            })}
          </div>
        </fieldset>
      )}

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Ventilation par projet</legend>
        {allocations.length === 0 && <p className="m-0 text-sm text-encre-douce">Aucun projet.</p>}
        {v.allocations.map((a, i) =>
          a._destroy ? null : (
            <div key={a.id ?? `n${i}`} data-line="" className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_auto]">
              <ProjectChoice ventilation={a} ligne={allocations.length > 1 ? allocations.indexOf(a) + 1 : undefined} onChoose={(project_id, project) => changeAllocation(i, { project_id, projet: project, budget_line_id: undefined, budget_line_settled: undefined })} />
              <label className={labelClass}>
                Montant HT
                <input type="text" inputMode="decimal" autoComplete="off" value={a.amount_euros} onChange={(e) => changeAllocation(i, { amount_euros: e.target.value })} className={`${field} tabular-nums`} />
              </label>
              <button type="button" onClick={(e) => afterRemoval(e.currentTarget, () => removeAllocation(i))} className={`${secondary} self-end`}>
                Retirer<span className="sr-only">{a.projet ? ` le projet « ${a.projet} »` : " ce projet"}</span>
              </button>
              {a.project_id && (
                <PlannedCostQuestion
                  key={a.project_id}
                  allocation={a}
                  expenseId={id}
                  supplier={{ id: v.supplier_contact_id, name: v.supplier || v.supplier_contact }}
                  isNew={!a.id || a.budget_line_id === undefined}
                  onChange={(change) => changeAllocation(i, change)}
                />
              )}
            </div>
          ),
        )}
        <button type="button" data-add="" onClick={() => set("allocations", [...v.allocations, { id: null, project_id: "", amount_euros: "", note: "" }])} className={`${secondary} self-start`}>
          Ajouter un projet
        </button>
      </fieldset>

      <fieldset className="m-0 grid gap-4 border-0 p-0 sm:grid-cols-2">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Paiement</legend>
        <Choice libelle="Mode de paiement" valeur={v.payment_type} options={options.paiements} onChange={(x) => set("payment_type", x)} />
        <label className={labelClass}>
          Date de facture
          <input type="date" value={v.invoice_date ?? ""} onChange={(e) => set("invoice_date", e.target.value || null)} className={field} {...aria("invoice_date")} />
        </label>
        <label className={labelClass}>
          Date de paiement
          <input type="date" value={v.payment_date ?? ""} onChange={(e) => set("payment_date", e.target.value || null)} className={field} {...aria("payment_date")} />
        </label>
        <label className="inline-flex min-h-11 items-center gap-2 self-end text-sm text-encre">
          <input type="checkbox" checked={v.reimbursed} onChange={(e) => set("reimbursed", e.target.checked)} className="h-5 w-5 accent-prune" />
          Remboursée
        </label>
      </fieldset>

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Justificatifs</legend>
        {v.justificatifs.length > 0 && (
          <ul className="m-0 flex list-none flex-col gap-1 p-0">
            {v.justificatifs.map((j) => (
              <li key={j.id} data-line="" className="flex flex-wrap items-center justify-between gap-2 text-sm">
                <span className="min-w-0 break-words">{j.nom}</span>
                <button type="button" onClick={(e) => remove(j.id, j.nom, e.currentTarget)} className={secondary}>
                  Retirer<span className="sr-only"> {j.nom}</span>
                </button>
              </li>
            ))}
          </ul>
        )}
        <label className={labelClass}>
          Ajouter des justificatifs
          <input type="file" data-add="" multiple onChange={(e) => setFiles(Array.from(e.target.files ?? []))} className={`min-h-11 text-sm text-encre ${focus}`} />
        </label>
        {files.length > 0 && (
          <p className="m-0 text-xs text-texte-discret">{files.length === 1 ? `1 fichier sera joint : ${files[0]!.name}` : `${files.length} fichiers seront joints.`}</p>
        )}
      </fieldset>

      <div className="flex flex-col gap-1">
        <span id={`${uid}-notes`} className="text-xs font-bold text-texte-discret">Notes</span>
        {v.notes_editable === false ? (
          <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
            Les notes de cette pièce portent un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
          </p>
        ) : (
          <DocumentEditor id={`${uid}-notes-editeur`} label="Notes" labelledBy={`${uid}-notes`} initial={v.notes_html ?? ""} onChange={(html) => set("notes_html", html)} />
        )}
      </div>

      <div className="sticky bottom-0 -mx-6 flex flex-wrap gap-2 border-t border-encre/7 bg-white px-6 py-3">
        <button type="submit" aria-disabled={sending || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {sending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onCancel} className={secondary}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Le projet d'une ligne de ventilation : il se cherche, groupé par type (v1).
// Plusieurs lignes, plusieurs champs « Projet » : le nom dit laquelle.
export function ProjectChoice({ ventilation: allocation, onChoose, ligne: row }: { ventilation: InputAllocation; onChoose: (key: string, label: string | null) => void; ligne?: number }) {
  return (
    <label className={labelClass}>
      Projet
      <SearchedChoice valeur={allocation.project_id} libelle={allocation.projet ?? null} search={(q, signal) => searchProjects(q, signal)} vide="Choisir un projet" etiquette={row ? `Projet, ligne ${row}` : "Projet"} onChoose={onChoose} />
    </label>
  );
}

export function Choice({
  libelle: label,
  valeur: value,
  options,
  onChange,
  vide: empty,
}: {
  libelle: string;
  valeur: string;
  options: { cle: string; libelle: string }[];
  onChange: (value: string) => void;
  vide?: string;
}) {
  return (
    <label className={labelClass}>
      {label}
      <select value={value} onChange={(e) => onChange(e.target.value)} className={field}>
        {empty !== undefined && <option value="">{empty}</option>}
        {options.map((o) => (
          <option key={o.cle} value={o.cle}>
            {o.libelle}
          </option>
        ))}
      </select>
    </label>
  );
}

// « Retirer » disparaît avec sa rangée : le focus passe au premier champ de la
// rangée suivante, sinon de la précédente, sinon à « Ajouter … » du groupe.
// Cherché avant le retrait, posé une fois l'écran à jour.
export function afterRemoval(button: HTMLElement, remove?: () => void) {
  const row = button.closest("[data-line]");
  const neighbourRecord = [row?.nextElementSibling, row?.previousElementSibling].find((x) => x?.matches("[data-line]"));
  const target =
    neighbourRecord?.querySelector<HTMLElement>("input, select, textarea, button") ?? button.closest("fieldset")?.querySelector<HTMLElement>("[data-add]") ?? null;
  remove?.();
  requestAnimationFrame(() => target?.focus());
}
