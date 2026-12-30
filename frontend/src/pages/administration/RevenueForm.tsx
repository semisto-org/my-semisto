import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import {
  searchContacts, createContact,
  saveRevenue,
  refusalMessage,
  transactionRefusalMessage,
  reconciliationRefusalMessage,
  reconcileRecord,
  refusalOf,
  removeRevenueReceipt,
  useRevenueForm,
  type RevenueRecord,
  type InputRow,
  type RevenueOptions,
  type Refusal,
  type RevenueValues,
  type InputAllocation,
} from "../../api/administration";
import { sendFile } from "../../api/directUpload";
import { focus } from "../academy/AcademyLayout";
import { DocumentEditor } from "../messaging/RichEditor";
import { Choice, ProjectChoice, afterRemoval, field as fieldClass, labelClass, secondary as secondaryClass, type Reconciled } from "./ExpenseForm";
import { SearchedChoice } from "./SearchSelect";

// Le formulaire d'une recette dans le tiroir (v1 `administratio/revenues/_form`) :
// Nouvelle recette, Modifier, Dupliquer. Le montant se saisit HT ou TVA
// comprise, en texte (« 1 234,56 », « 12.345,67 ») ; les lignes multi-taux, la
// ventilation par projet, la contribution au fonctionnement et les
// justificatifs suivent. Rien ne part avant « Enregistrer ». Dans un exercice
// clôturé, seuls l'encaissement et l'affectation se modifient encore (v1
// `Revenue::FISCAL_FREE_ATTRIBUTES`) : le reste est figé à l'écran et ne part pas.

export function RevenueForm({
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
  // Le mouvement dont on crée la recette (Rapprochement) : la pièce s'y rapproche à l'enregistrement.
  depuis?: number | null;
  titleId: string;
  entete: ReactNode;
  onSaved: (record: RevenueRecord, created: boolean, reconciliation?: Reconciled) => void;
  onCancel: () => void;
}) {
  const query = useRevenueForm({ id, dupliquer: duplicate, depuis: from });
  const title = id ? "Modifier la recette" : duplicate ? "Dupliquer la recette" : from ? "Nouvelle recette depuis un mouvement" : "Nouvelle recette";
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

const cleanRows = (rows: InputRow[]) =>
  rows.filter((l) => l.id || !l._destroy).map(({ id, label, amount_euros, vat_rate, _destroy }) => ({ id: id ?? undefined, label, amount_euros, vat_rate, _destroy: _destroy || undefined }));
const cleanAllocations = (v: InputAllocation[]) =>
  v.filter((a) => a.id || !a._destroy).map(({ id, project_id, amount_euros, note, _destroy }) => ({ id: id ?? undefined, project_id, amount_euros, note, _destroy: _destroy || undefined }));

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
  initial: RevenueValues;
  options: RevenueOptions;
  onSaved: (record: RevenueRecord, created: boolean, reconciliation?: Reconciled) => void;
  onCancel: () => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const [v, setV] = useState<RevenueValues>(initial);
  const [files, setFiles] = useState<File[]>([]);
  const [sending, setSending] = useState(false);
  const [refusal, setRefusal] = useState<Refusal | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const alert = useRef<HTMLDivElement>(null);
  const first = useRef<HTMLInputElement>(null);
  const frozen = initial.verrouillee;
  const set = <K extends keyof RevenueValues>(key: K, value: RevenueValues[K]) => setV((x) => ({ ...x, [key]: value }));

  useEffect(() => {
    if (!frozen) first.current?.focus();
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
      // Ce qui reste libre dans un exercice clôturé.
      const body: Record<string, unknown> = {
        status: v.status,
        pole_id: v.pole_id,
        contribution_euros: v.contribution_euros,
        payment_method: v.payment_method,
        received_at: v.received_at ?? "",
        allocations_attributes: cleanAllocations(v.allocations),
      };
      if (!frozen)
        Object.assign(body, {
          name: v.name,
          structure_id: v.structure_id,
          contact_id: v.contact_id,
          category: v.category,
          legal_rubric: v.legal_rubric,
          vat_included: v.vat_included,
          amount_euros: v.amount_euros,
          vat_rate: v.vat_rate,
          registration_income: v.registration_income,
          date: v.date ?? "",
          lines_attributes: cleanRows(v.lines),
        });
      if (v.notes_editable !== false && v.notes_html !== initial.notes_html) body.notes_html = v.notes_html;
      if (documents.length) body.documents = documents;
      const record = await saveRevenue(id, body);
      // Née d'un mouvement : la pièce s'y rapproche tout de suite. Si le rapprochement
      // est refusé, la recette existe : on le dit, sans la recréer.
      let reconciliation: Reconciled | undefined;
      if (from && id === null) {
        try {
          await reconcileRecord(from, "Revenue", record.id);
          reconciliation = { fait: true };
        } catch (err) {
          reconciliation = { fait: false, message: reconciliationRefusalMessage(refusalOf(err)) };
        }
      }
      client.invalidateQueries({ queryKey: ["administratif"] });
      onSaved(record, id === null, reconciliation);
    } catch (err) {
      setSending(false);
      setRefusal(refusalOf(err));
    }
  };

  const remove = (attachmentId: number, name: string, button: HTMLElement) => {
    if (!id) return;
    removeRevenueReceipt(id, attachmentId).then(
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
  // Une rangée retirée reste dans la liste, marquée `_destroy` : les autres
  // gardent leur clé, et le focus peut passer à la voisine.
  const removeRow = (i: number) => set("lines", v.lines.map((l, j) => (j === i ? { ...l, _destroy: true } : l)));
  const changeAllocation = (i: number, a: Partial<InputAllocation>) => set("allocations", v.allocations.map((x, j) => (j === i ? { ...x, ...a } : x)));
  const removeAllocation = (i: number) => set("allocations", v.allocations.map((x, j) => (j === i ? { ...x, _destroy: true } : x)));
  const grey = "disabled:bg-fond-vide disabled:text-texte-discret";

  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-recette">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {frozen && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention">
          Cette pièce est dans un exercice clôturé : seuls l'encaissement, le pôle, la contribution et la ventilation par projet se modifient encore.
        </p>
      )}
      {initial.peppol && <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">Cette recette est rattachée à une facture de vente Billit : la synchro ne la proposera plus.</p>}
      {from && (
        <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="depuis-mouvement">
          La recette part des libellés, de la date et du montant du mouvement ; elle y sera rapprochée à l'enregistrement.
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
          <input
            ref={first}
            required
            value={v.name}
            onChange={(e) => set("name", e.target.value)}
            placeholder="ex. Vente de plants, subside…"
            disabled={frozen}
            className={`${fieldClass} ${grey}`}
            {...aria("name")}
          />
        </label>
        {options.structures.length > 1 && (
          <label className={labelClass}>
            Structure
            <select value={v.structure_id} onChange={(e) => set("structure_id", e.target.value)} disabled={frozen} className={`${fieldClass} ${grey}`} {...aria("structure", "structure_id")}>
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
          <select value={v.status} onChange={(e) => set("status", e.target.value)} className={fieldClass} {...aria("status")}>
            {options.statuts.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        <label className={labelClass}>
          Client ou payeur
          <SearchedChoice
            valeur={v.contact_id}
            libelle={v.contact}
            search={searchContacts}
            creer={createContact}
            vide="Aucun client"
            etiquette="Client ou payeur"
            disabled={frozen}
            invalid={invalid("contact", "contact_id")}
            describedBy={invalid("contact", "contact_id") ? `${uid}-refus` : undefined}
            onChoose={(key, label) => {
              set("contact_id", key);
              set("contact", label);
            }}
          />
        </label>
        <label className={labelClass}>
          Catégorie
          <input
            value={v.category}
            onChange={(e) => set("category", e.target.value)}
            list={`${uid}-categories`}
            autoComplete="off"
            placeholder="ex. Ventes, Subsides…"
            disabled={frozen}
            className={`${fieldClass} ${grey}`}
            {...aria("category")}
          />
          <datalist id={`${uid}-categories`}>
            {options.categories.map((c) => (
              <option key={c} value={c} />
            ))}
          </datalist>
        </label>
        <label className={labelClass}>
          Rubrique des comptes annuels
          <select value={v.legal_rubric} onChange={(e) => set("legal_rubric", e.target.value)} disabled={frozen} className={`${fieldClass} ${grey}`} {...aria("legal_rubric")}>
            <option value="">Selon la catégorie</option>
            {options.rubriques.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>

      <fieldset className="m-0 grid gap-4 border-0 p-0 sm:grid-cols-2" disabled={frozen}>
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
            className={`${fieldClass} tabular-nums ${grey}`}
            {...aria("amount_euros", "amount_excl_vat_euros", "amount_excl_vat_cents")}
          />
          {rows.length > 0 && <span className="font-normal text-texte-discret">Avec des lignes, ce sont elles qui font le montant.</span>}
        </label>
        <Choice libelle="Taux de TVA" valeur={v.vat_rate} options={options.taux} onChange={(x) => set("vat_rate", x)} />
      </fieldset>

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0" disabled={frozen}>
        <legend className="mb-2 p-0 text-sm font-black text-encre">Lignes à plusieurs taux</legend>
        {rows.length === 0 && <p className="m-0 text-sm text-encre-douce">Une seule ligne : le montant et le taux ci-dessus. Par exemple, une vente de plants à 6 % et sa livraison à 21 % font deux lignes.</p>}
        {v.lines.map((l, i) =>
          l._destroy ? null : (
            <div key={l.id ?? `n${i}`} data-line="" className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_1fr_auto]">
              <label className={labelClass}>
                Libellé de la ligne
                <input value={l.label} onChange={(e) => changeRow(i, { label: e.target.value })} className={fieldClass} />
              </label>
              <label className={labelClass}>
                Montant HT
                <input type="text" inputMode="decimal" autoComplete="off" value={l.amount_euros} onChange={(e) => changeRow(i, { amount_euros: e.target.value })} className={`${fieldClass} tabular-nums`} />
              </label>
              <Choice libelle="Taux" valeur={l.vat_rate} options={options.taux} onChange={(x) => changeRow(i, { vat_rate: x })} />
              <button type="button" onClick={(e) => afterRemoval(e.currentTarget, () => removeRow(i))} className={`${secondaryClass} self-end`}>
                Retirer<span className="sr-only"> la ligne {l.label || i + 1}</span>
              </button>
            </div>
          ),
        )}
        <button type="button" data-add="" onClick={() => set("lines", [...v.lines, { id: null, label: "", amount_euros: "", vat_rate: v.vat_rate }])} className={`${secondaryClass} self-start`}>
          Ajouter une ligne
        </button>
      </fieldset>

      <div className="grid gap-4 sm:grid-cols-2">
        <Choice libelle="Pôle" valeur={v.pole_id} options={options.poles} vide="Aucun pôle" onChange={(x) => set("pole_id", x)} />
        <label className={labelClass}>
          Contribution au fonctionnement, en euros
          <input
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="0,00"
            value={v.contribution_euros}
            onChange={(e) => set("contribution_euros", e.target.value)}
            aria-describedby={`${uid}-contribution`}
            className={`${fieldClass} tabular-nums`}
            {...aria("contribution_euros", "contribution_cents")}
          />
          <span id={`${uid}-contribution`} className="font-normal text-texte-discret">
            La part de cette recette reversée au fonctionnement de l'ASBL. Laisse 0 s'il n'y en a pas.
          </span>
        </label>
      </div>

      {(
        <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
          <legend className="mb-2 p-0 text-sm font-black text-encre">Ventilation par projet</legend>
          {allocations.length === 0 && <p className="m-0 text-sm text-encre-douce">Aucun projet. Le plus souvent : une seule ligne avec tout le HT.</p>}
          {v.allocations.map((a, i) =>
            a._destroy ? null : (
              <div key={a.id ?? `n${i}`} data-line="" className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_auto]">
                <ProjectChoice ventilation={a} ligne={allocations.length > 1 ? allocations.indexOf(a) + 1 : undefined} onChoose={(project_id, project) => changeAllocation(i, { project_id, projet: project })} />
                <label className={labelClass}>
                  Montant HT
                  <input type="text" inputMode="decimal" autoComplete="off" value={a.amount_euros} onChange={(e) => changeAllocation(i, { amount_euros: e.target.value })} className={`${fieldClass} tabular-nums`} />
                </label>
                <button type="button" onClick={(e) => afterRemoval(e.currentTarget, () => removeAllocation(i))} className={`${secondaryClass} self-end`}>
                  Retirer<span className="sr-only">{a.projet ? ` le projet « ${a.projet} »` : " ce projet"}</span>
                </button>
              </div>
            ),
          )}
          <button type="button" data-add="" onClick={() => set("allocations", [...v.allocations, { id: null, project_id: "", amount_euros: "", note: "" }])} className={`${secondaryClass} self-start`}>
            Ventiler sur un projet
          </button>
          <label className="flex items-start gap-2 text-sm text-encre">
            <input
              type="checkbox"
              checked={v.registration_income}
              onChange={(e) => set("registration_income", e.target.checked)}
              disabled={frozen}
              className="mt-3 h-5 w-5 flex-none accent-prune"
            />
            <span className="flex min-h-11 flex-col justify-center">
              Recette d'inscriptions
              <span className="text-xs text-texte-discret">Ces inscriptions sont déjà comptées dans Academy par leurs paiements : le bilan de la formation ne la compte pas une seconde fois.</span>
            </span>
          </label>
        </fieldset>
      )}

      <fieldset className="m-0 grid gap-4 border-0 p-0 sm:grid-cols-2">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Encaissement</legend>
        <Choice libelle="Mode d'encaissement" valeur={v.payment_method} options={options.encaissements} onChange={(x) => set("payment_method", x)} />
        <label className={labelClass}>
          Date
          <input type="date" value={v.date ?? ""} onChange={(e) => set("date", e.target.value || null)} disabled={frozen} className={`${fieldClass} ${grey}`} {...aria("date")} />
        </label>
        <label className={labelClass}>
          Date d'encaissement
          <input type="date" value={v.received_at ?? ""} onChange={(e) => set("received_at", e.target.value || null)} className={fieldClass} {...aria("received_at")} />
        </label>
      </fieldset>

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0" disabled={frozen}>
        <legend className="mb-2 p-0 text-sm font-black text-encre">Justificatifs</legend>
        {v.justificatifs.length > 0 && (
          <ul className="m-0 flex list-none flex-col gap-1 p-0">
            {v.justificatifs.map((j) => (
              <li key={j.id} data-line="" className="flex flex-wrap items-center justify-between gap-2 text-sm">
                <span className="min-w-0 break-words">{j.nom}</span>
                <button type="button" onClick={(e) => remove(j.id, j.nom, e.currentTarget)} className={secondaryClass}>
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
        <button type="button" onClick={onCancel} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
