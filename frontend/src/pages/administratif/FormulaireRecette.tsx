import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import {
  chercherContacts, creerContact,
  enregistrerRecette,
  messageRefus,
  messageRefusMouvement,
  messageRefusRapprochement,
  rapprocherPiece,
  refusDe,
  retirerJustificatifRecette,
  useFormulaireRecette,
  type FicheRecette,
  type LigneSaisie,
  type OptionsRecette,
  type Refus,
  type ValeursRecette,
  type VentilationSaisie,
} from "../../api/administratif";
import { envoyerFichier } from "../../api/envoiDirect";
import { focus } from "../academy/CadreAcademy";
import { EditeurRiche } from "../messagerie/EditeurRiche";
import { Choix, ChoixProjet, apresRetrait, champ, etiquette, secondaire, type Rapprochee } from "./FormulaireDepense";
import { ChoixCherche } from "./ChoixCherche";

// Le formulaire d'une recette dans le tiroir (v1 `administratio/revenues/_form`) :
// Nouvelle recette, Modifier, Dupliquer. Le montant se saisit HT ou TVA
// comprise, en texte (« 1 234,56 », « 12.345,67 ») ; les lignes multi-taux, la
// ventilation par projet, la contribution au fonctionnement et les
// justificatifs suivent. Rien ne part avant « Enregistrer ». Dans un exercice
// clôturé, seuls l'encaissement et l'affectation se modifient encore (v1
// `Revenue::FISCAL_FREE_ATTRIBUTES`) : le reste est figé à l'écran et ne part pas.

export function FormulaireRecette({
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
  // Le mouvement dont on crée la recette (Rapprochement) : la pièce s'y rapproche à l'enregistrement.
  depuis?: number | null;
  titreId: string;
  entete: ReactNode;
  onEnregistree: (fiche: FicheRecette, creee: boolean, rapprochement?: Rapprochee) => void;
  onAnnuler: () => void;
}) {
  const requete = useFormulaireRecette({ id, dupliquer, depuis });
  const titre = id ? "Modifier la recette" : dupliquer ? "Dupliquer la recette" : depuis ? "Nouvelle recette depuis un mouvement" : "Nouvelle recette";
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

const nettoyerLignes = (lignes: LigneSaisie[]) =>
  lignes.filter((l) => l.id || !l._destroy).map(({ id, label, amount_euros, vat_rate, _destroy }) => ({ id: id ?? undefined, label, amount_euros, vat_rate, _destroy: _destroy || undefined }));
const nettoyerVentilations = (v: VentilationSaisie[]) =>
  v.filter((a) => a.id || !a._destroy).map(({ id, project_id, amount_euros, note, _destroy }) => ({ id: id ?? undefined, project_id, amount_euros, note, _destroy: _destroy || undefined }));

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
  initial: ValeursRecette;
  options: OptionsRecette;
  onEnregistree: (fiche: FicheRecette, creee: boolean, rapprochement?: Rapprochee) => void;
  onAnnuler: () => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const [v, setV] = useState<ValeursRecette>(initial);
  const [fichiers, setFichiers] = useState<File[]>([]);
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState<Refus | null>(null);
  const [annonce, setAnnonce] = useState("");
  const alerte = useRef<HTMLDivElement>(null);
  const premier = useRef<HTMLInputElement>(null);
  const figee = initial.verrouillee;
  const poser = <K extends keyof ValeursRecette>(cle: K, valeur: ValeursRecette[K]) => setV((x) => ({ ...x, [cle]: valeur }));

  useEffect(() => {
    if (!figee) premier.current?.focus();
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
      // Ce qui reste libre dans un exercice clôturé.
      const corps: Record<string, unknown> = {
        status: v.status,
        pole_id: v.pole_id,
        contribution_euros: v.contribution_euros,
        payment_method: v.payment_method,
        received_at: v.received_at ?? "",
        allocations_attributes: nettoyerVentilations(v.allocations),
      };
      if (!figee)
        Object.assign(corps, {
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
          lines_attributes: nettoyerLignes(v.lines),
        });
      if (v.notes_editable !== false && v.notes_html !== initial.notes_html) corps.notes_html = v.notes_html;
      if (documents.length) corps.documents = documents;
      const fiche = await enregistrerRecette(id, corps);
      // Née d'un mouvement : la pièce s'y rapproche tout de suite. Si le rapprochement
      // est refusé, la recette existe : on le dit, sans la recréer.
      let rapprochement: Rapprochee | undefined;
      if (depuis && id === null) {
        try {
          await rapprocherPiece(depuis, "Revenue", fiche.id);
          rapprochement = { fait: true };
        } catch (err) {
          rapprochement = { fait: false, message: messageRefusRapprochement(refusDe(err)) };
        }
      }
      client.invalidateQueries({ queryKey: ["administratif"] });
      onEnregistree(fiche, id === null, rapprochement);
    } catch (err) {
      setEnvoi(false);
      setRefus(refusDe(err));
    }
  };

  const retirer = (attachmentId: number, nom: string, bouton: HTMLElement) => {
    if (!id) return;
    retirerJustificatifRecette(id, attachmentId).then(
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
  // Une rangée retirée reste dans la liste, marquée `_destroy` : les autres
  // gardent leur clé, et le focus peut passer à la voisine.
  const retirerLigne = (i: number) => poser("lines", v.lines.map((l, j) => (j === i ? { ...l, _destroy: true } : l)));
  const changerVentilation = (i: number, a: Partial<VentilationSaisie>) => poser("allocations", v.allocations.map((x, j) => (j === i ? { ...x, ...a } : x)));
  const retirerVentilation = (i: number) => poser("allocations", v.allocations.map((x, j) => (j === i ? { ...x, _destroy: true } : x)));
  const grise = "disabled:bg-fond-vide disabled:text-texte-discret";

  return (
    <form onSubmit={envoyer} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-recette">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {figee && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention">
          Cette pièce est dans un exercice clôturé : seuls l'encaissement, le pôle, la contribution et la ventilation par projet se modifient encore.
        </p>
      )}
      {initial.peppol && <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">Cette recette est rattachée à une facture de vente Billit : la synchro ne la proposera plus.</p>}
      {depuis && (
        <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="depuis-mouvement">
          La recette part des libellés, de la date et du montant du mouvement ; elle y sera rapprochée à l'enregistrement.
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
          <input
            ref={premier}
            required
            value={v.name}
            onChange={(e) => poser("name", e.target.value)}
            placeholder="ex. Vente de plants, subside…"
            disabled={figee}
            className={`${champ} ${grise}`}
            {...aria("name")}
          />
        </label>
        {options.structures.length > 1 && (
          <label className={etiquette}>
            Structure
            <select value={v.structure_id} onChange={(e) => poser("structure_id", e.target.value)} disabled={figee} className={`${champ} ${grise}`} {...aria("structure", "structure_id")}>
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
          Client ou payeur
          <ChoixCherche
            valeur={v.contact_id}
            libelle={v.contact}
            chercher={chercherContacts}
            creer={creerContact}
            vide="Aucun client"
            etiquette="Client ou payeur"
            desactive={figee}
            invalide={invalide("contact", "contact_id")}
            decritPar={invalide("contact", "contact_id") ? `${uid}-refus` : undefined}
            onChoisir={(cle, libelle) => {
              poser("contact_id", cle);
              poser("contact", libelle);
            }}
          />
        </label>
        <label className={etiquette}>
          Catégorie
          <input
            value={v.category}
            onChange={(e) => poser("category", e.target.value)}
            list={`${uid}-categories`}
            autoComplete="off"
            placeholder="ex. Ventes, Subsides…"
            disabled={figee}
            className={`${champ} ${grise}`}
            {...aria("category")}
          />
          <datalist id={`${uid}-categories`}>
            {options.categories.map((c) => (
              <option key={c} value={c} />
            ))}
          </datalist>
        </label>
        <label className={etiquette}>
          Rubrique des comptes annuels
          <select value={v.legal_rubric} onChange={(e) => poser("legal_rubric", e.target.value)} disabled={figee} className={`${champ} ${grise}`} {...aria("legal_rubric")}>
            <option value="">Selon la catégorie</option>
            {options.rubriques.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>

      <fieldset className="m-0 grid gap-4 border-0 p-0 sm:grid-cols-2" disabled={figee}>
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
              <label key={String(valeur)} className="inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/10 px-3 text-sm text-encre has-[:checked]:border-[var(--color-pole-heroes)] has-[:checked]:font-bold">
                <input type="radio" name={`${uid}-tvac`} checked={v.vat_included === valeur} onChange={() => poser("vat_included", valeur as boolean)} className="h-4 w-4 accent-[var(--color-pole-heroes)]" />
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
            className={`${champ} tabular-nums ${grise}`}
            {...aria("amount_euros", "amount_excl_vat_euros", "amount_excl_vat_cents")}
          />
          {lignes.length > 0 && <span className="font-normal text-texte-discret">Avec des lignes, ce sont elles qui font le montant.</span>}
        </label>
        <Choix libelle="Taux de TVA" valeur={v.vat_rate} options={options.taux} onChange={(x) => poser("vat_rate", x)} />
      </fieldset>

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0" disabled={figee}>
        <legend className="mb-2 p-0 text-sm font-black text-encre">Lignes à plusieurs taux</legend>
        {lignes.length === 0 && <p className="m-0 text-sm text-encre-douce">Une seule ligne : le montant et le taux ci-dessus. Par exemple, une vente de plants à 6 % et sa livraison à 21 % font deux lignes.</p>}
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
        <Choix libelle="Pôle" valeur={v.pole_id} options={options.poles} vide="Aucun pôle" onChange={(x) => poser("pole_id", x)} />
        <label className={etiquette}>
          Contribution au fonctionnement, en euros
          <input
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="0,00"
            value={v.contribution_euros}
            onChange={(e) => poser("contribution_euros", e.target.value)}
            aria-describedby={`${uid}-contribution`}
            className={`${champ} tabular-nums`}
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
          {ventilations.length === 0 && <p className="m-0 text-sm text-encre-douce">Aucun projet. Le plus souvent : une seule ligne avec tout le HT.</p>}
          {v.allocations.map((a, i) =>
            a._destroy ? null : (
              <div key={a.id ?? `n${i}`} data-rangee="" className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_auto]">
                <ChoixProjet ventilation={a} ligne={ventilations.length > 1 ? ventilations.indexOf(a) + 1 : undefined} onChoisir={(project_id, projet) => changerVentilation(i, { project_id, projet })} />
                <label className={etiquette}>
                  Montant HT
                  <input type="text" inputMode="decimal" autoComplete="off" value={a.amount_euros} onChange={(e) => changerVentilation(i, { amount_euros: e.target.value })} className={`${champ} tabular-nums`} />
                </label>
                <button type="button" onClick={(e) => apresRetrait(e.currentTarget, () => retirerVentilation(i))} className={`${secondaire} self-end`}>
                  Retirer<span className="sr-only">{a.projet ? ` le projet « ${a.projet} »` : " ce projet"}</span>
                </button>
              </div>
            ),
          )}
          <button type="button" data-ajouter="" onClick={() => poser("allocations", [...v.allocations, { id: null, project_id: "", amount_euros: "", note: "" }])} className={`${secondaire} self-start`}>
            Ventiler sur un projet
          </button>
          <label className="flex items-start gap-2 text-sm text-encre">
            <input
              type="checkbox"
              checked={v.registration_income}
              onChange={(e) => poser("registration_income", e.target.checked)}
              disabled={figee}
              className="mt-3 h-5 w-5 flex-none accent-[var(--color-pole-heroes)]"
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
        <Choix libelle="Mode d'encaissement" valeur={v.payment_method} options={options.encaissements} onChange={(x) => poser("payment_method", x)} />
        <label className={etiquette}>
          Date
          <input type="date" value={v.date ?? ""} onChange={(e) => poser("date", e.target.value || null)} disabled={figee} className={`${champ} ${grise}`} {...aria("date")} />
        </label>
        <label className={etiquette}>
          Date d'encaissement
          <input type="date" value={v.received_at ?? ""} onChange={(e) => poser("received_at", e.target.value || null)} className={champ} {...aria("received_at")} />
        </label>
      </fieldset>

      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0" disabled={figee}>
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
          <EditeurRiche id={`${uid}-notes-editeur`} label="Notes" labelledBy={`${uid}-notes`} avance initial={v.notes_html ?? ""} onChange={(html) => poser("notes_html", html)} />
        )}
      </div>

      <div className="sticky bottom-0 -mx-6 flex flex-wrap gap-2 border-t border-encre/7 bg-white px-6 py-3">
        <button type="submit" aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-[var(--color-pole-heroes)] px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}
