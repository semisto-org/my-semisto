import { useEffect, useId, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useQueryClient } from "@tanstack/react-query";
import { messageRefus, refusDe } from "../../api/administratif";
import {
  creerStructure,
  modifierStructure,
  supprimerStructure,
  useStructures,
  type SaisieStructure,
  type Structure,
  type VueStructures,
} from "../../api/administratifReglages";
import { carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { lien } from "./PiecesCommunes";
import { Annonce, boutonDanger, boutonPrincipal, boutonSecondaire, champ, etiquette, Section, useAnnonce, useErreur, usage } from "./ReglagesCommuns";

// Administratif › Structures (v1 `administratio/structures`) : les structures
// juridiques du hub, leurs pièces et leur régime TVA ; modifier une structure
// (identité commerciale comprise), en ajouter une, supprimer celle qui ne
// porte rien.

// Le focus après un geste : l'élément nommé s'il existe encore, sinon le titre
// de la liste, une fois l'écran redessiné.
export function useRetourFocus(secours: string, donnees: unknown) {
  const [cible, setCible] = useState<string | null>(null);
  useEffect(() => {
    if (!cible) return;
    (document.getElementById(cible) ?? document.getElementById(secours))?.focus();
    setCible(null);
  }, [cible, donnees, secours]);
  return setCible;
}

export function Structures() {
  const lentille = useLentilleAdministratif();
  const [params] = useSearchParams();
  const requete = useStructures(params, lentille === true);
  const { texte, annoncer } = useAnnonce();
  const [ouverte, setOuverte] = useState<number | null>(null);
  const retour = useRetourFocus("structures-liste", requete.data);

  return (
    <CadreAdministratif<VueStructures>
      titre="Structures"
      ecran="structures"
      lentille={lentille}
      requete={requete}
      nonFiltre
      sousTitre={() => "Les structures juridiques du hub : chaque pièce comptable appartient à l'une d'elles, chacune avec son régime TVA."}
    >
      {(v) => (
        <div className="flex min-w-0 flex-col gap-8">
          <Annonce texte={texte} />
          <Section titre="Structures" id="structures-liste" compte={v.structures.length}>
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {v.structures.map((s) => (
                <li key={s.id}>
                  <CarteStructure
                    s={s}
                    vue={v}
                    ouverte={ouverte === s.id}
                    basculer={() => setOuverte(ouverte === s.id ? null : s.id)}
                    fermer={(message) => {
                      setOuverte(null);
                      if (message) annoncer(message);
                      retour(`modifier-structure-${s.id}`);
                    }}
                    supprimee={(message) => {
                      annoncer(message);
                      retour("structures-liste");
                    }}
                  />
                </li>
              ))}
            </ul>
          </Section>
          <Section titre="Ajouter une structure" id="structures-ajout">
            <Ajout vue={v} annoncer={annoncer} />
          </Section>
        </div>
      )}
    </CadreAdministratif>
  );
}

function CarteStructure({
  s,
  vue,
  ouverte,
  basculer,
  fermer,
  supprimee,
}: {
  s: Structure;
  vue: VueStructures;
  ouverte: boolean;
  basculer: () => void;
  fermer: (message: string | null) => void;
  supprimee: (message: string) => void;
}) {
  const formulaire = useId();
  return (
    <article className={`${carte} flex flex-col gap-3 p-4`} data-testid="carte-structure">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0">
          <h3 className="m-0 flex flex-wrap items-center gap-2 text-base font-black text-encre">
            <span className="min-w-0 break-words">{s.name}</span>
            {s.default && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">Par défaut</span>}
            <span
              className={`rounded-full px-2 py-0.5 text-xs font-bold ${s.vat_regime.cle === "franchise" ? "bg-tuile-ble text-ton-attention" : "bg-lichen-100 text-lichen-700"}`}
            >
              {s.vat_regime.libelle}
            </span>
          </h3>
          <p className="mb-0 mt-1 text-sm text-texte-discret">
            {[s.enterprise_number && `BCE ${s.enterprise_number}`, usage(s.depenses, s.recettes)].filter(Boolean).join(" · ")}
          </p>
          {s.manquant.length > 0 && (
            <p className="mb-0 mt-2 rounded-lg bg-amber-50 px-3 py-2 text-xs text-amber-800" data-testid="incomplete">
              Incomplète pour émettre un devis : il manque {s.manquant.join(", ")}.
            </p>
          )}
        </div>
        <button
          id={`modifier-structure-${s.id}`}
          type="button"
          aria-expanded={ouverte}
          aria-controls={formulaire}
          aria-label={`Modifier « ${s.name} »`}
          onClick={basculer}
          className={boutonSecondaire}
        >
          {ouverte ? "Fermer" : "Modifier"}
        </button>
      </div>
      {ouverte && (
        <div id={formulaire}>
          <FormulaireStructure s={s} vue={vue} fermer={fermer} />
        </div>
      )}
      {s.supprimable && <SuppressionStructure s={s} supprimee={supprimee} />}
    </article>
  );
}

const valeurs = (s: Structure) => ({
  name: s.name,
  enterprise_number: s.enterprise_number ?? "",
  vat_regime: s.vat_regime.cle,
  default: s.default,
  address: s.address ?? "",
  email: s.email ?? "",
  phone: s.phone ?? "",
  iban: s.iban ?? "",
  website: s.website ?? "",
  terms_url: s.terms_url ?? "",
  next_invoice_number: String(s.next_invoice_number),
  recommand_company_id: s.recommand_company_id ?? "",
});

function FormulaireStructure({ s, vue, fermer }: { s: Structure; vue: VueStructures; fermer: (message: string | null) => void }) {
  const client = useQueryClient();
  const [v, setV] = useState(valeurs(s));
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();
  const id = useId();
  const texteChamp = (nom: keyof typeof v, libelle: string, extra: Record<string, unknown> = {}) => (
    <label className={etiquette}>
      {libelle}
      <input
        {...e.attributs(nom)}
        type="text"
        value={String(v[nom])}
        onChange={(ev) => setV({ ...v, [nom]: ev.target.value })}
        className={`${champ} border-filet-champ`}
        {...extra}
      />
      {e.sous(nom)}
    </label>
  );
  // Le premier champ reçoit le focus à l'ouverture.
  useEffect(() => {
    document.getElementById(`${id}-nom`)?.focus();
  }, [id]);

  const envoyer = (ev: FormEvent) => {
    ev.preventDefault();
    if (envoi) return;
    if (!v.name.trim()) return e.poser("Le nom doit être rempli.", { name: ["Le nom doit être rempli."] });
    setEnvoi(true);
    e.poser(null);
    const saisie: SaisieStructure = { ...v };
    modifierStructure(s.id, saisie).then(
      (r) => client.invalidateQueries({ queryKey: ["administratif"] }).then(() => fermer(r.message)),
      (err) => {
        setEnvoi(false);
        const refus = refusDe(err);
        e.poser(messageRefus(refus), refus.champs);
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate className="flex flex-col gap-4 border-t border-encre/7 pt-4" aria-label={`Modifier « ${s.name} »`}>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={etiquette}>
          Nom
          <input
            {...e.attributs("name")}
            id={`${id}-nom`}
            type="text"
            value={v.name}
            onChange={(ev) => setV({ ...v, name: ev.target.value })}
            className={`${champ} border-filet-champ`}
          />
          {e.sous("name")}
        </label>
        {texteChamp("enterprise_number", "N° d'entreprise", { placeholder: "0000.000.000" })}
        <label className={etiquette}>
          Régime TVA
          <select
            {...e.attributs("vat_regime")}
            value={v.vat_regime}
            onChange={(ev) => setV({ ...v, vat_regime: ev.target.value })}
            className={`${champ} border-filet-champ`}
          >
            {vue.regimes.map((r) => (
              <option key={r.cle} value={r.cle}>
                {r.libelle}
              </option>
            ))}
          </select>
          {e.sous("vat_regime")}
        </label>
        <label className="flex min-h-11 items-center gap-2 self-end text-sm text-encre">
          <input type="checkbox" checked={v.default} onChange={(ev) => setV({ ...v, default: ev.target.checked })} className="h-5 w-5" />
          Structure par défaut
        </label>
      </div>
      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 border-t border-encre/7 p-0 pt-3">
        <legend className="p-0 text-sm font-black text-encre">Coordonnées pour les documents</legend>
        <p className="m-0 text-xs text-texte-discret">Ce que porteront les devis émis sous cette structure : à qui écrire, où payer, à quelles conditions.</p>
        <div className="grid gap-3 sm:grid-cols-2">
          <label className={`${etiquette} sm:col-span-2`}>
            Adresse
            <textarea
              {...e.attributs("address")}
              rows={3}
              value={v.address}
              onChange={(ev) => setV({ ...v, address: ev.target.value })}
              className={`${champ} border-filet-champ`}
            />
            {e.sous("address")}
          </label>
          {texteChamp("email", "Courriel", { type: "email", inputMode: "email", autoComplete: "off" })}
          {texteChamp("phone", "Téléphone", { type: "tel" })}
          {texteChamp("iban", "IBAN", { placeholder: "BE00 0000 0000 0000" })}
          {texteChamp("terms_url", "Conditions générales (adresse web)", { type: "url", inputMode: "url", placeholder: "https://" })}
          {texteChamp("website", "Site web", { type: "url", inputMode: "url", placeholder: "https://" })}
          <label className={etiquette}>
            Prochain n° de facture
            <input
              {...e.attributs("next_invoice_number")}
              type="text"
              inputMode="numeric"
              value={v.next_invoice_number}
              onChange={(ev) => setV({ ...v, next_invoice_number: ev.target.value })}
              className={`${champ} border-filet-champ`}
            />
            <span className="text-xs font-normal text-texte-discret">Il ne peut pas redescendre sous une facture déjà émise.</span>
            {e.sous("next_invoice_number")}
          </label>
          <label className={etiquette}>
            Identifiant Recommand
            <input
              {...e.attributs("recommand_company_id")}
              type="text"
              value={v.recommand_company_id}
              onChange={(ev) => setV({ ...v, recommand_company_id: ev.target.value })}
              placeholder="c_…"
              className={`${champ} border-filet-champ font-mono`}
            />
            <span className="text-xs font-normal text-texte-discret">
              Pour envoyer ses factures par Peppol. Vide : celui de la configuration, pour la structure par défaut.
            </span>
            {e.sous("recommand_company_id")}
          </label>
        </div>
      </fieldset>
      {e.bloc}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={envoi || undefined} className={boutonPrincipal}>
          {envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={() => fermer(null)} className={boutonSecondaire}>
          Annuler
        </button>
        <Lien url={vue.liens.messages_factures} className={`${lien} inline-flex min-h-11 items-center text-sm`}>
          Le message des factures envoyées par courriel
        </Lien>
      </div>
    </form>
  );
}

function SuppressionStructure({ s, supprimee }: { s: Structure; supprimee: (message: string) => void }) {
  const client = useQueryClient();
  const [ouvert, setOuvert] = useState(false);
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();
  useEffect(() => {
    if (ouvert) document.getElementById(`confirmer-suppression-${s.id}`)?.focus();
  }, [ouvert, s.id]);

  if (!ouvert)
    return (
      <div>
        <button
          id={`supprimer-structure-${s.id}`}
          type="button"
          onClick={() => setOuvert(true)}
          aria-label={`Supprimer « ${s.name} »`}
          className={`inline-flex min-h-11 items-center rounded-full border border-danger-500/40 bg-white px-4 text-sm font-bold text-ton-erreur ${focus}`}
        >
          Supprimer
        </button>
      </div>
    );
  return (
    <div className="flex flex-col gap-2 rounded-xl border border-danger-500/30 bg-tuile-rose p-3">
      <p className="m-0 text-sm text-encre">Supprimer « {s.name} » ? Elle ne porte aucune pièce.</p>
      {e.bloc}
      <div className="flex flex-wrap gap-2">
        <button
          id={`confirmer-suppression-${s.id}`}
          type="button"
          aria-disabled={envoi || undefined}
          onClick={() => {
            if (envoi) return;
            setEnvoi(true);
            supprimerStructure(s.id).then(
              (r) => client.invalidateQueries({ queryKey: ["administratif"] }).then(() => supprimee(r.message)),
              (err) => {
                setEnvoi(false);
                e.poser(messageRefus(refusDe(err), "La suppression n'a pas abouti. Réessaie."));
              },
            );
          }}
          className={boutonDanger}
        >
          {envoi ? "Suppression…" : "Supprimer définitivement"}
        </button>
        <button
          type="button"
          onClick={() => {
            setOuvert(false);
            requestAnimationFrame(() => document.getElementById(`supprimer-structure-${s.id}`)?.focus());
          }}
          className={boutonSecondaire}
        >
          Annuler
        </button>
      </div>
    </div>
  );
}

function Ajout({ vue, annoncer }: { vue: VueStructures; annoncer: (t: string) => void }) {
  const client = useQueryClient();
  const vide = { name: "", enterprise_number: "", vat_regime: "normal" };
  const [v, setV] = useState(vide);
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();

  const envoyer = (ev: FormEvent) => {
    ev.preventDefault();
    if (envoi) return;
    if (!v.name.trim()) return e.poser("Le nom doit être rempli.", { name: ["Le nom doit être rempli."] });
    setEnvoi(true);
    e.poser(null);
    creerStructure(v).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          setEnvoi(false);
          setV(vide);
          annoncer(`${r.message} « ${v.name.trim()} » rejoint la liste.`);
        }),
      (err) => {
        setEnvoi(false);
        const refus = refusDe(err);
        e.poser(messageRefus(refus), refus.champs);
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate className={`${carte} flex flex-col gap-3 p-4`} aria-labelledby="structures-ajout">
      <div className="grid gap-3 sm:grid-cols-3">
        <label className={etiquette}>
          Nom
          <input
            {...e.attributs("name")}
            type="text"
            value={v.name}
            placeholder="ex. Asso Exemple"
            onChange={(ev) => setV({ ...v, name: ev.target.value })}
            className={`${champ} border-filet-champ`}
          />
          {e.sous("name")}
        </label>
        <label className={etiquette}>
          N° d'entreprise
          <input
            {...e.attributs("enterprise_number")}
            type="text"
            value={v.enterprise_number}
            placeholder="0000.000.000"
            onChange={(ev) => setV({ ...v, enterprise_number: ev.target.value })}
            className={`${champ} border-filet-champ`}
          />
          {e.sous("enterprise_number")}
        </label>
        <label className={etiquette}>
          Régime TVA
          <select value={v.vat_regime} onChange={(ev) => setV({ ...v, vat_regime: ev.target.value })} className={`${champ} border-filet-champ`}>
            {vue.regimes.map((r) => (
              <option key={r.cle} value={r.cle}>
                {r.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>
      {e.bloc}
      <div>
        <button type="submit" aria-disabled={envoi || undefined} className={boutonPrincipal}>
          {envoi ? "Création…" : "Créer la structure"}
        </button>
      </div>
    </form>
  );
}
