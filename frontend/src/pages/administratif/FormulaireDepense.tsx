import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import {
  chercherContacts, creerContact,
  chercherProjets,
  enregistrerDepense,
  messageRefus,
  messageRefusMouvement,
  messageRefusRapprochement,
  rapprocherPiece,
  refusDe,
  retirerJustificatif,
  useFormulaireDepense,
  type FicheDepense,
  type LigneSaisie,
  type Refus,
  type ValeursDepense,
  type VentilationSaisie,
} from "../../api/administratif";
import { envoyerFichier } from "../../api/envoiDirect";
import { focus } from "../academy/CadreAcademy";
import { EditeurDocument } from "../messagerie/EditeurRiche";
import { ChoixCherche } from "./ChoixCherche";
import { PlannedCostQuestion } from "./PlannedCostQuestion";

// Le formulaire d'une dépense dans le tiroir (v1 `administratio/expenses/_form`) :
// Nouvelle dépense, Modifier, Dupliquer (la copie part des champs qui se
// répètent, montants vides). Le montant se saisit HT ou TVA comprise, en texte
// (« 1 234,56 », « 12.345,67 ») ; les lignes multi-taux, la ventilation par
// projet et les justificatifs suivent. Rien ne part avant « Enregistrer ».

export const champ = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-encre ${focus}`;
export const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
export const secondaire = `inline-flex min-h-11 items-center rounded-full border border-encre/10 bg-white px-4 text-sm font-bold text-encre ${focus}`;

export function FormulaireDepense({
  id,
  dupliquer,
  depuis = null,
  titreId,
  entete,
  onEnregistree,
  onAnnuler,
}: {
  id: number | null;
  dupliquer: number | null;
  // Le mouvement dont on crée la dépense (Rapprochement) : la pièce s'y rapproche à l'enregistrement.
  depuis?: number | null;
  titreId: string;
  entete: ReactNode;
  onEnregistree: (fiche: FicheDepense, creee: boolean, rapprochement?: Rapprochee) => void;
  onAnnuler: () => void;
}) {
  const requete = useFormulaireDepense({ id, dupliquer, depuis });
  const titre = id ? "Modifier la dépense" : dupliquer ? "Dupliquer la dépense" : depuis ? "Nouvelle dépense depuis un mouvement" : "Nouvelle dépense";
  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
        <h2 id={titreId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {titre}
        </h2>
        {entete}
      </header>
      {requete.data ? (
        <Champs key={`${id}-${dupliquer}-${depuis}`} id={id} depuis={id || dupliquer ? null : depuis} initial={requete.data.valeurs} options={requete.data.options} onEnregistree={onEnregistree} onAnnuler={onAnnuler} />
      ) : requete.isError ? (
        <p role="alert" className="m-0 px-6 py-5">
          {messageRefusMouvement(refusDe(requete.error), "Impossible de charger le formulaire.")}
        </p>
      ) : (
        <p role="status" className="m-0 px-6 py-5 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

type Options = NonNullable<ReturnType<typeof useFormulaireDepense>["data"]>["options"];

// Le sort du rapprochement quand la pièce naît d'un mouvement.
export type Rapprochee = { fait: true } | { fait: false; message: string };

function Champs({
  id,
  depuis,
  initial,
  options,
  onEnregistree,
  onAnnuler,
}: {
  id: number | null;
  depuis: number | null;
  initial: ValeursDepense;
  options: Options;
  onEnregistree: (fiche: FicheDepense, creee: boolean, rapprochement?: Rapprochee) => void;
  onAnnuler: () => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const [v, setV] = useState<ValeursDepense>(initial);
  const [fichiers, setFichiers] = useState<File[]>([]);
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState<Refus | null>(null);
  const [annonce, setAnnonce] = useState("");
  const alerte = useRef<HTMLDivElement>(null);
  const premier = useRef<HTMLInputElement>(null);
  const poser = <K extends keyof ValeursDepense>(cle: K, valeur: ValeursDepense[K]) => setV((x) => ({ ...x, [cle]: valeur }));

  useEffect(() => {
    if (!initial.verrouillee) premier.current?.focus();
  }, []); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (refus) alerte.current?.focus();
  }, [refus]);

  const invalide = (...cles: string[]) => cles.some((c) => (refus?.champs?.[c]?.length ?? 0) > 0);
  const aria = (...cles: string[]) => (invalide(...cles) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    try {
      const documents = [];
      for (const f of fichiers) documents.push(await envoyerFichier(f, { hubId: null }));
      const corps: Record<string, unknown> = {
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
      if (v.notes_editable !== false && v.notes_html !== initial.notes_html) corps.notes_html = v.notes_html;
      if (documents.length) corps.documents = documents;
      const fiche = await enregistrerDepense(id, corps);
      // Née d'un mouvement : la pièce s'y rapproche tout de suite. Si le rapprochement
      // est refusé, la dépense existe : on le dit, sans la recréer.
      let rapprochement: Rapprochee | undefined;
      if (depuis && id === null) {
        try {
          await rapprocherPiece(depuis, "Expense", fiche.id);
          rapprochement = { fait: true };
        } catch (err) {
          rapprochement = { fait: false, message: messageRefusRapprochement(refusDe(err)) };
        }
      }
      client.invalidateQueries({ queryKey: ["administratif"] });
      client.invalidateQueries({ queryKey: ["academy"] });
      onEnregistree(fiche, id === null, rapprochement);
    } catch (err) {
      setEnvoi(false);
      setRefus(refusDe(err));
    }
  };

  const retirer = (attachmentId: number, nom: string, bouton: HTMLElement) => {
    if (!id) return;
    retirerJustificatif(id, attachmentId).then(
      () => {
        apresRetrait(bouton);
        poser(
          "justificatifs",
          v.justificatifs.filter((j) => j.id !== attachmentId),
        );
        client.invalidateQueries({ queryKey: ["administratif"] });
        setAnnonce(`${nom} retiré. Le fichier reste lisible depuis le journal de la pièce.`);
      },
      (err) => setRefus(refusDe(err)),
    );
  };

  const lignes = v.lines.filter((l) => !l._destroy);
  const ventilations = v.allocations.filter((a) => !a._destroy);
  const changerLigne = (i: number, ligne: Partial<LigneSaisie>) => poser("lines", v.lines.map((l, j) => (j === i ? { ...l, ...ligne } : l)));
  // Une rangée retirée reste dans la liste, marquée `_destroy` (Rails ne crée
  // pas une rangée neuve ainsi marquée) : les autres gardent leur clé, et le
  // focus peut passer à la voisine.
  const retirerLigne = (i: number) => poser("lines", v.lines.map((l, j) => (j === i ? { ...l, _destroy: true } : l)));
  const changerVentilation = (i: number, a: Partial<VentilationSaisie>) => poser("allocations", v.allocations.map((x, j) => (j === i ? { ...x, ...a } : x)));
  const retirerVentilation = (i: number) => poser("allocations", v.allocations.map((x, j) => (j === i ? { ...x, _destroy: true } : x)));

  return (
    <form onSubmit={envoyer} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-depense">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {initial.verrouillee && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention">
          Cette pièce est dans un exercice clôturé : seuls le suivi du paiement et l'affectation (pôles, projets) se modifient encore.
        </p>
      )}
      {depuis && (
        <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="depuis-mouvement">
          La dépense part des libellés, de la date et du montant du mouvement ; elle y sera rapprochée à l'enregistrement.
        </p>
      )}
      {refus && (
        <div id={`${uid}-refus`} ref={alerte} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {messageRefus(refus)}
        </div>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        <label className={`${etiquette} sm:col-span-2`}>
          Objet
          <input ref={premier} required value={v.name} onChange={(e) => poser("name", e.target.value)} className={champ} {...aria("name")} />
        </label>
        {options.structures.length > 1 && (
          <label className={etiquette}>
            Structure
            <select value={v.structure_id} onChange={(e) => poser("structure_id", e.target.value)} className={champ} {...aria("structure", "structure_id")}>
              {options.structures.map((o) => (
                <option key={o.cle} value={o.cle}>
                  {o.libelle}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={etiquette}>
          Statut
          <select value={v.status} onChange={(e) => poser("status", e.target.value)} className={champ} {...aria("status")}>
            {options.statuts.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        <label className={etiquette}>
          Fournisseur (nom affiché)
          <input value={v.supplier} onChange={(e) => poser("supplier", e.target.value)} className={champ} />
        </label>
        <label className={etiquette}>
          Contact fournisseur
          <ChoixCherche
            valeur={v.supplier_contact_id}
            libelle={v.supplier_contact}
            chercher={chercherContacts}
            creer={creerContact}
            vide="Aucun contact"
            etiquette="Contact fournisseur"
            invalide={invalide("supplier_contact")}
            decritPar={invalide("supplier_contact") ? `${uid}-refus` : undefined}
            onChoisir={(cle, libelle) => {
              poser("supplier_contact_id", cle);
              poser("supplier_contact", libelle);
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
            ].map(([valeur, libelle]) => (
              <label key={String(valeur)} className="inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/10 px-3 text-sm text-encre has-[:checked]:border-prune has-[:checked]:font-bold">
                <input type="radio" name={`${uid}-tvac`} checked={v.vat_included === valeur} onChange={() => poser("vat_included", valeur as boolean)} className="h-4 w-4 accent-prune" />
                {libelle as string}
              </label>
            ))}
          </div>
        </div>
        <label className={etiquette}>
          Montant, en euros
          <input
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="0,00"
            value={v.amount_euros}
            onChange={(e) => poser("amount_euros", e.target.value)}
            disabled={lignes.length > 0}
            className={`${champ} tabular-nums disabled:bg-fond-vide disabled:text-texte-discret`}
            {...aria("amount_euros", "amount_excl_vat_euros")}
          />
          {lignes.length > 0 && <span className="font-normal text-texte-discret">Avec des lignes, ce sont elles qui font le montant.</span>}
        </label>
        <Choix libelle="Taux de TVA" valeur={v.vat_rate} options={options.taux} onChange={(x) => poser("vat_rate", x)} />
        <Choix libelle="Zone de facturation" valeur={v.billing_zone} options={options.zones} onChange={(x) => poser("billing_zone", x)} />
        <Choix libelle="TVA à autoliquider" valeur={v.eu_vat_rate} options={options.taux_autoliquidation} onChange={(x) => poser("eu_vat_rate", x)} />
        <Choix libelle="Nature de l'achat" valeur={v.supply_nature} options={options.natures} onChange={(x) => poser("supply_nature", x)} />
      </fieldset>

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Lignes à plusieurs taux</legend>
        {lignes.length === 0 && <p className="m-0 text-sm text-encre-douce">Une seule ligne : le montant et le taux ci-dessus.</p>}
        {v.lines.map((l, i) =>
          l._destroy ? null : (
            <div key={l.id ?? `n${i}`} data-rangee="" className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_1fr_auto]">
              <label className={etiquette}>
                Libellé de la ligne
                <input value={l.label} onChange={(e) => changerLigne(i, { label: e.target.value })} className={champ} />
              </label>
              <label className={etiquette}>
                Montant HT
                <input type="text" inputMode="decimal" autoComplete="off" value={l.amount_euros} onChange={(e) => changerLigne(i, { amount_euros: e.target.value })} className={`${champ} tabular-nums`} />
              </label>
              <Choix libelle="Taux" valeur={l.vat_rate} options={options.taux} onChange={(x) => changerLigne(i, { vat_rate: x })} />
              <button type="button" onClick={(e) => apresRetrait(e.currentTarget, () => retirerLigne(i))} className={`${secondaire} self-end`}>
                Retirer<span className="sr-only"> la ligne {l.label || i + 1}</span>
              </button>
            </div>
          ),
        )}
        <button type="button" data-ajouter="" onClick={() => poser("lines", [...v.lines, { id: null, label: "", amount_euros: "", vat_rate: v.vat_rate }])} className={`${secondaire} self-start`}>
          Ajouter une ligne
        </button>
      </fieldset>

      <div className="grid gap-4 sm:grid-cols-2">
        <Choix libelle="Type de dépense" valeur={v.expense_type} options={options.types} onChange={(x) => poser("expense_type", x)} />
        <label className={etiquette}>
          Catégorie
          <input value={v.category} onChange={(e) => poser("category", e.target.value)} list={`${uid}-categories`} autoComplete="off" className={champ} />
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
              const coche = v.pole_ids.includes(p.cle);
              return (
                <label key={p.cle} className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
                  <input
                    type="checkbox"
                    checked={coche}
                    onChange={() => poser("pole_ids", coche ? v.pole_ids.filter((x) => x !== p.cle) : [...v.pole_ids, p.cle])}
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
        {ventilations.length === 0 && <p className="m-0 text-sm text-encre-douce">Aucun projet.</p>}
        {v.allocations.map((a, i) =>
          a._destroy ? null : (
            <div key={a.id ?? `n${i}`} data-rangee="" className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_auto]">
              <ChoixProjet ventilation={a} ligne={ventilations.length > 1 ? ventilations.indexOf(a) + 1 : undefined} onChoisir={(project_id, projet) => changerVentilation(i, { project_id, projet, budget_line_id: undefined, budget_line_settled: undefined })} />
              <label className={etiquette}>
                Montant HT
                <input type="text" inputMode="decimal" autoComplete="off" value={a.amount_euros} onChange={(e) => changerVentilation(i, { amount_euros: e.target.value })} className={`${champ} tabular-nums`} />
              </label>
              <button type="button" onClick={(e) => apresRetrait(e.currentTarget, () => retirerVentilation(i))} className={`${secondaire} self-end`}>
                Retirer<span className="sr-only">{a.projet ? ` le projet « ${a.projet} »` : " ce projet"}</span>
              </button>
              {a.project_id && (
                <PlannedCostQuestion
                  key={a.project_id}
                  allocation={a}
                  expenseId={id}
                  supplier={{ id: v.supplier_contact_id, name: v.supplier || v.supplier_contact }}
                  isNew={!a.id || a.budget_line_id === undefined}
                  onChange={(change) => changerVentilation(i, change)}
                />
              )}
            </div>
          ),
        )}
        <button type="button" data-ajouter="" onClick={() => poser("allocations", [...v.allocations, { id: null, project_id: "", amount_euros: "", note: "" }])} className={`${secondaire} self-start`}>
          Ajouter un projet
        </button>
      </fieldset>

      <fieldset className="m-0 grid gap-4 border-0 p-0 sm:grid-cols-2">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Paiement</legend>
        <Choix libelle="Mode de paiement" valeur={v.payment_type} options={options.paiements} onChange={(x) => poser("payment_type", x)} />
        <label className={etiquette}>
          Date de facture
          <input type="date" value={v.invoice_date ?? ""} onChange={(e) => poser("invoice_date", e.target.value || null)} className={champ} {...aria("invoice_date")} />
        </label>
        <label className={etiquette}>
          Date de paiement
          <input type="date" value={v.payment_date ?? ""} onChange={(e) => poser("payment_date", e.target.value || null)} className={champ} {...aria("payment_date")} />
        </label>
        <label className="inline-flex min-h-11 items-center gap-2 self-end text-sm text-encre">
          <input type="checkbox" checked={v.reimbursed} onChange={(e) => poser("reimbursed", e.target.checked)} className="h-5 w-5 accent-prune" />
          Remboursée
        </label>
      </fieldset>

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Justificatifs</legend>
        {v.justificatifs.length > 0 && (
          <ul className="m-0 flex list-none flex-col gap-1 p-0">
            {v.justificatifs.map((j) => (
              <li key={j.id} data-rangee="" className="flex flex-wrap items-center justify-between gap-2 text-sm">
                <span className="min-w-0 break-words">{j.nom}</span>
                <button type="button" onClick={(e) => retirer(j.id, j.nom, e.currentTarget)} className={secondaire}>
                  Retirer<span className="sr-only"> {j.nom}</span>
                </button>
              </li>
            ))}
          </ul>
        )}
        <label className={etiquette}>
          Ajouter des justificatifs
          <input type="file" data-ajouter="" multiple onChange={(e) => setFichiers(Array.from(e.target.files ?? []))} className={`min-h-11 text-sm text-encre ${focus}`} />
        </label>
        {fichiers.length > 0 && (
          <p className="m-0 text-xs text-texte-discret">{fichiers.length === 1 ? `1 fichier sera joint : ${fichiers[0]!.name}` : `${fichiers.length} fichiers seront joints.`}</p>
        )}
      </fieldset>

      <div className="flex flex-col gap-1">
        <span id={`${uid}-notes`} className="text-xs font-bold text-texte-discret">Notes</span>
        {v.notes_editable === false ? (
          <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
            Les notes de cette pièce portent un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
          </p>
        ) : (
          <EditeurDocument id={`${uid}-notes-editeur`} label="Notes" labelledBy={`${uid}-notes`} initial={v.notes_html ?? ""} onChange={(html) => poser("notes_html", html)} />
        )}
      </div>

      <div className="sticky bottom-0 -mx-6 flex flex-wrap gap-2 border-t border-encre/7 bg-white px-6 py-3">
        <button type="submit" aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Le projet d'une ligne de ventilation : il se cherche, groupé par type (v1).
// Plusieurs lignes, plusieurs champs « Projet » : le nom dit laquelle.
export function ChoixProjet({ ventilation, onChoisir, ligne }: { ventilation: VentilationSaisie; onChoisir: (cle: string, libelle: string | null) => void; ligne?: number }) {
  return (
    <label className={etiquette}>
      Projet
      <ChoixCherche valeur={ventilation.project_id} libelle={ventilation.projet ?? null} chercher={(q, signal) => chercherProjets(q, signal)} vide="Choisir un projet" etiquette={ligne ? `Projet, ligne ${ligne}` : "Projet"} onChoisir={onChoisir} />
    </label>
  );
}

export function Choix({
  libelle,
  valeur,
  options,
  onChange,
  vide,
}: {
  libelle: string;
  valeur: string;
  options: { cle: string; libelle: string }[];
  onChange: (valeur: string) => void;
  vide?: string;
}) {
  return (
    <label className={etiquette}>
      {libelle}
      <select value={valeur} onChange={(e) => onChange(e.target.value)} className={champ}>
        {vide !== undefined && <option value="">{vide}</option>}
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
export function apresRetrait(bouton: HTMLElement, retirer?: () => void) {
  const rangee = bouton.closest("[data-rangee]");
  const voisine = [rangee?.nextElementSibling, rangee?.previousElementSibling].find((x) => x?.matches("[data-rangee]"));
  const cible =
    voisine?.querySelector<HTMLElement>("input, select, textarea, button") ?? bouton.closest("fieldset")?.querySelector<HTMLElement>("[data-ajouter]") ?? null;
  retirer?.();
  requestAnimationFrame(() => cible?.focus());
}
