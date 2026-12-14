import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { CHAMPS_CONTACT, chercherContacts, messageRefus, modifierFournisseur, refusDe, type ChampContact, type Refus } from "../../api/administratif";
import {
  enregistrerFacture,
  lireAcheteur,
  lireAcomptes,
  texteRefus,
  useFormulaireFacture,
  type Acheteur,
  type Acompte,
  type FicheFacture,
  type FormulaireFacture as Donnees,
  type LigneSaisieFacture,
  type ValeursFacture,
} from "../../api/administratifFactures";
import { focus } from "../academy/CadreAcademy";
import { ChampTva } from "../../ui/ChampTva";
import { ChoixCherche } from "./ChoixCherche";
import { Choix, apresRetrait, champ, etiquette, secondaire } from "./FormulaireDepense";

// Le brouillon d'une facture (v1 `administratio/invoices/_form`), dans le
// tiroir : objet, structure émettrice, client (liste avec recherche, et la
// fiche de facturation qu'on corrige sans quitter le formulaire), pôle, prix
// saisis HTVA ou TVAC, lignes (texte, séparateurs, acompte déduit), dates,
// référence du client et note. Les prix se tapent « 1 234,56 » : le serveur les
// lit strictement. Aucun total n'est calculé ici : la TVA, l'arrondi au cent et
// la numérotation restent ceux du serveur, qui les montre dans la fiche.

type Ligne = LigneSaisieFacture & { cle: string };

export function FormulaireFacture({
  fiche,
  source,
  titreId,
  entete,
  onEnregistree,
  onAnnuler,
}: {
  // null : une nouvelle facture.
  fiche: FicheFacture | null;
  source: { recette: string | null; dupliquer: string | null };
  titreId: string;
  entete: ReactNode;
  onEnregistree: (id: number, creee: boolean) => void;
  onAnnuler: () => void;
}) {
  const requete = useFormulaireFacture(fiche ? {} : source, true);
  const titre = fiche ? (fiche.kind === "credit_note" ? "Modifier la note de crédit" : "Modifier le brouillon") : source.dupliquer ? "Dupliquer une facture" : "Nouvelle facture";
  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
        <h2 id={titreId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {titre}
        </h2>
        {entete}
      </header>
      {requete.data ? (
        <Champs
          key={`${fiche?.id ?? "nouvelle"}-${source.recette}-${source.dupliquer}`}
          fiche={fiche}
          donnees={requete.data}
          initial={fiche ? fiche.valeurs : requete.data.valeurs}
          acheteurInitial={fiche ? fiche.acheteur : requete.data.acheteur}
          recette={fiche ? null : source.recette}
          duplication={!fiche && !!source.dupliquer}
          onEnregistree={onEnregistree}
          onAnnuler={onAnnuler}
        />
      ) : requete.isError ? (
        <p role="alert" className="m-0 px-6 py-5">
          {messageRefus(refusDe(requete.error), "Impossible de charger le formulaire.")}
        </p>
      ) : (
        <p role="status" className="m-0 px-6 py-5 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

const euroSaisi = (cents: number) => (cents / 100).toFixed(2).replace(".", ",");

function Champs({
  fiche,
  donnees,
  initial,
  acheteurInitial,
  recette,
  duplication,
  onEnregistree,
  onAnnuler,
}: {
  fiche: FicheFacture | null;
  donnees: Donnees;
  initial: ValeursFacture;
  acheteurInitial: Acheteur | null;
  recette: string | null;
  duplication: boolean;
  onEnregistree: (id: number, creee: boolean) => void;
  onAnnuler: () => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const note = fiche?.kind === "credit_note";
  const compteur = useRef(0);
  const [v, setV] = useState({
    title: initial.title,
    structure_id: initial.structure_id ?? donnees.structures[0]?.cle ?? "",
    contact_id: initial.contact_id ?? "",
    contact: initial.contact,
    pole_id: initial.pole_id ?? "",
    issue_date: initial.issue_date ?? "",
    due_date: initial.due_date ?? "",
    buyer_reference: initial.buyer_reference,
    note: initial.note,
    prices_include_vat: initial.prices_include_vat,
  });
  const [lignes, setLignes] = useState<Ligne[]>(() => initial.lignes.map((l, i) => ({ ...l, cle: `l${l.id ?? `n${i}`}` })));
  const [acheteur, setAcheteur] = useState<Acheteur | null>(acheteurInitial);
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState<Refus | null>(null);
  const [texte, setTexte] = useState<string | null>(null);
  const alerte = useRef<HTMLDivElement>(null);
  const [viser, setViser] = useState<string | null>(null);
  const premier = useRef<HTMLInputElement>(null);
  useEffect(() => {
    premier.current?.focus();
  }, []);
  useEffect(() => {
    if (refus || texte) alerte.current?.focus();
  }, [refus, texte]);
  useEffect(() => {
    if (!viser) return;
    document.querySelector<HTMLElement>(`[data-ligne="${viser}"] [data-champ]`)?.focus();
    setViser(null);
  }, [viser]);

  const invalide = (...cles: string[]) => cles.some((c) => (refus?.champs?.[c]?.length ?? 0) > 0);
  const aria = (...cles: string[]) => (invalide(...cles) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});
  const visibles = lignes.filter((l) => !l._destroy);

  const changer = (cle: string, x: Partial<LigneSaisieFacture>) => setLignes((ls) => ls.map((l) => (l.cle === cle ? { ...l, ...x } : l)));
  const ajouter = (l: Omit<Ligne, "cle">) => {
    const cle = `n${compteur.current++}`;
    setLignes((ls) => [...ls, { ...l, cle }]);
    setViser(cle);
  };
  const retirer = (l: Ligne) => setLignes((ls) => (l.id ? ls.map((x) => (x.cle === l.cle ? { ...x, _destroy: true } : x)) : ls.filter((x) => x.cle !== l.cle)));
  const deplacer = (cle: string, sens: -1 | 1) =>
    setLignes((ls) => {
      const vis = ls.filter((l) => !l._destroy);
      const i = vis.findIndex((l) => l.cle === cle);
      const j = i + sens;
      if (i < 0 || j < 0 || j >= vis.length) return ls;
      const a = ls.indexOf(vis[i]!);
      const b = ls.indexOf(vis[j]!);
      const copie = [...ls];
      [copie[a], copie[b]] = [copie[b]!, copie[a]!];
      return copie;
    });

  const choisirClient = (cle: string, libelle: string | null) => {
    setV((x) => ({ ...x, contact_id: cle, contact: libelle }));
    setAcheteur(null);
    if (cle) lireAcheteur(cle).then(setAcheteur, () => setAcheteur(null));
  };

  const enregistrer = (ev: FormEvent) => {
    ev.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    setTexte(null);
    const corps: Record<string, unknown> = {
      title: v.title,
      issue_date: v.issue_date,
      buyer_reference: v.buyer_reference,
      note: v.note,
      prices_include_vat: v.prices_include_vat,
      lines: lignes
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
      Object.assign(corps, { structure_id: v.structure_id, contact_id: v.contact_id, pole_id: v.pole_id, due_date: v.due_date });
    }
    if (recette) corps.from_revenue_id = recette;
    enregistrerFacture(fiche?.id ?? null, corps).then(
      (f) => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        onEnregistree(f.id, !fiche);
      },
      (e) => {
        setEnvoi(false);
        const r = refusDe(e);
        setRefus(r);
        setTexte(texteRefus(e, "L'enregistrement n'a pas abouti. Réessaie."));
      },
    );
  };

  const section = "m-0 flex flex-col gap-3 border-0 p-0";
  const legende = "mb-1 p-0 text-sm font-black text-encre";

  return (
    <form onSubmit={enregistrer} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-facture">
      {texte && (
        <div id={`${uid}-refus`} ref={alerte} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {texte}
        </div>
      )}
      {recette && initial.revenue && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-prune" data-testid="indice-recette">
          <strong>Recette : {initial.revenue}.</strong> Cette facture justifie une recette déjà en compta : à l'émission, son PDF s'y attache et ses montants ne bougent pas.
        </p>
      )}
      {duplication && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-prune" data-testid="indice-duplication">
          Le client, l'objet et les lignes (prix compris) sont repris : adapte ce qui change. Le numéro et les dates seront posés à l'émission ; une nouvelle recette suivra.
        </p>
      )}
      {note && fiche?.credited_invoice && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-prune" data-testid="indice-credit">
          <strong>Annule la facture : {fiche.credited_invoice.label}.</strong>
          {fiche.creditable_cents !== null && fiche.creditable_cents !== undefined ? ` Reste à créditer : ${(fiche.creditable_cents / 100).toLocaleString("fr-BE", { style: "currency", currency: "EUR" })}.` : ""}
        </p>
      )}

      <fieldset className={section}>
        <legend className={legende}>Facture</legend>
        <label className={etiquette}>
          Objet
          <input
            ref={premier}
            value={v.title}
            onChange={(e) => setV({ ...v, title: e.target.value })}
            placeholder="Conception de votre jardin-forêt : acompte de 50 %"
            required
            className={champ}
            {...aria("title")}
          />
        </label>
        {!note && (
          <>
            <Choix libelle="Émise par" valeur={v.structure_id} options={donnees.structures} onChange={(x) => setV({ ...v, structure_id: x })} />
            <div className={etiquette}>
              <span aria-hidden="true">Client</span>
              <ChoixCherche valeur={v.contact_id} libelle={v.contact} chercher={chercherContacts} vide="Aucun client" etiquette="Client" onChoisir={choisirClient} testId="choix-client" />
            </div>
            {v.contact_id && <FicheClient acheteur={acheteur} onChange={setAcheteur} />}
            <Choix libelle="Pôle" valeur={v.pole_id} options={donnees.poles} vide="Aucun" onChange={(x) => setV({ ...v, pole_id: x })} />
          </>
        )}
      </fieldset>

      <fieldset className={section}>
        <legend className={legende}>Lignes</legend>
        <div role="radiogroup" aria-label="Prix saisis" className="flex flex-wrap items-center gap-2 text-xs font-bold text-texte-discret">
          <span aria-hidden="true">Prix saisis</span>
          {(
            [
              [false, "HTVA", "Le prix unitaire est hors TVA ; la TVA s'ajoute par taux."],
              [true, "TVAC", "Le prix unitaire est TVA comprise : le total TVAC reste au cent près (un kit à 49 € fait 49,00 €)."],
            ] as const
          ).map(([valeur, libelle, aide]) => (
            <label key={libelle} title={aide} className="inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/10 px-3 text-sm text-encre has-[:checked]:border-[var(--color-pole-heroes)] has-[:checked]:font-bold">
              <input type="radio" name={`${uid}-prix`} checked={v.prices_include_vat === valeur} onChange={() => setV({ ...v, prices_include_vat: valeur })} className="h-4 w-4 accent-[var(--color-pole-heroes)]" />
              {libelle}
            </label>
          ))}
        </div>

        {visibles.length === 0 && <p className="m-0 text-sm text-encre-douce">Aucune ligne. Ajoute une ligne, un séparateur ou un acompte déduit.</p>}
        {lignes.map((l) => {
          if (l._destroy) return null;
          const n = visibles.indexOf(l) + 1;
          const sfx = visibles.length > 1 ? `, ligne ${n}` : "";
          return (
            <div key={l.cle} data-rangee="" data-ligne={l.cle} className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_1fr]" data-testid={`ligne-${l.kind}`}>
              {l.kind === "section" ? (
                <label className={`${etiquette} sm:col-span-3`}>
                  Titre de la section{sfx}
                  <input data-champ="" value={l.description} onChange={(e) => changer(l.cle, { description: e.target.value })} placeholder="Plantation de printemps" className={champ} />
                </label>
              ) : (
                <>
                  <label className={`${etiquette} sm:col-span-3`}>
                    {l.kind === "advance" ? `Acompte déjà facturé${sfx}` : `Description${sfx}`}
                    <input
                      data-champ=""
                      value={l.description}
                      onChange={(e) => changer(l.cle, { description: e.target.value })}
                      placeholder={l.kind === "advance" ? "Acompte déjà facturé : facture n° … du …" : ""}
                      className={champ}
                      {...aria("lines.description", "lines_attributes.description")}
                    />
                  </label>
                  {l.kind === "item" && (
                    <label className={etiquette}>
                      Quantité{sfx}
                      <input inputMode="decimal" autoComplete="off" value={l.quantity} onChange={(e) => changer(l.cle, { quantity: e.target.value })} className={`${champ} text-right tabular-nums`} {...aria("lines.quantity")} />
                    </label>
                  )}
                  <label className={`${etiquette} ${l.kind === "advance" ? "sm:col-start-2" : ""}`}>
                    {l.kind === "advance" ? `Montant de l'acompte retranché${sfx}` : `${v.prices_include_vat ? "Prix unitaire TVAC" : "Prix unitaire HT"}${sfx}`}
                    <input
                      inputMode="decimal"
                      autoComplete="off"
                      placeholder="0,00"
                      value={l.unit_price_euros}
                      onChange={(e) => changer(l.cle, { unit_price_euros: e.target.value })}
                      className={`${champ} text-right tabular-nums`}
                      {...aria("lines.unit_price_euros", "lines.unit_price_cents", "lines_attributes.unit_price_euros")}
                    />
                  </label>
                  <Choix libelle={`TVA${sfx}`} valeur={l.vat_rate} options={donnees.taux} onChange={(x) => changer(l.cle, { vat_rate: x })} />
                </>
              )}
              <div className="flex flex-wrap items-center gap-2 sm:col-span-3">
                <button type="button" onClick={() => deplacer(l.cle, -1)} disabled={visibles[0] === l} className={`${secondaire} disabled:opacity-40`}>
                  Monter<span className="sr-only"> la ligne {n}</span>
                </button>
                <button type="button" onClick={() => deplacer(l.cle, 1)} disabled={visibles[visibles.length - 1] === l} className={`${secondaire} disabled:opacity-40`}>
                  Descendre<span className="sr-only"> la ligne {n}</span>
                </button>
                <button type="button" onClick={(ev) => apresRetrait(ev.currentTarget, () => retirer(l))} className={secondaire}>
                  {l.kind === "section" ? "Retirer le séparateur" : l.kind === "advance" ? "Retirer l'acompte" : "Retirer la ligne"}
                  <span className="sr-only"> {n}</span>
                </button>
              </div>
            </div>
          );
        })}

        <div className="flex flex-wrap items-center gap-2">
          <button type="button" data-ajouter="" onClick={() => ajouter({ id: null, kind: "item", description: "", quantity: "1", unit_price_euros: "", vat_rate: donnees.taux_defaut })} className={secondaire}>
            Ajouter une ligne
          </button>
          <button type="button" onClick={() => ajouter({ id: null, kind: "section", description: "", quantity: "1", unit_price_euros: "", vat_rate: donnees.taux_defaut })} className={secondaire} title="Un titre de section, sans montant, pour regrouper les lignes qui suivent.">
            Ajouter un séparateur
          </button>
        </div>
        {!note && (
          <Acomptes
            contactId={v.contact_id}
            inclutTva={v.prices_include_vat}
            factureId={fiche?.id ?? null}
            deja={lignes.filter((l) => !l._destroy && l.kind === "advance").map((l) => l.advance_revenue_id).filter(Boolean) as string[]}
            onAjouter={(a) =>
              a.lines.forEach((l) =>
                ajouter({ id: null, kind: "advance", description: l.description, quantity: "1", unit_price_euros: euroSaisi(l.unit_price_cents), vat_rate: String(l.vat_rate), advance_revenue_id: String(l.advance_revenue_id) }),
              )
            }
            onManuel={() => ajouter({ id: null, kind: "advance", description: "", quantity: "1", unit_price_euros: "", vat_rate: donnees.taux_defaut })}
          />
        )}
      </fieldset>

      <fieldset className={`${section} sm:grid sm:grid-cols-2`}>
        <legend className={legende}>Dates et références</legend>
        <label className={etiquette}>
          Date de la facture
          <input type="date" value={v.issue_date} onChange={(e) => setV({ ...v, issue_date: e.target.value })} className={champ} {...aria("issue_date")} />
          <span className="font-normal text-encre-douce">Vide : le jour de l'émission.</span>
        </label>
        {!note && (
          <label className={etiquette}>
            Échéance
            <input type="date" value={v.due_date} onChange={(e) => setV({ ...v, due_date: e.target.value })} className={champ} {...aria("due_date")} />
            <span className="font-normal text-encre-douce">Vide : 30 jours après la facture.</span>
          </label>
        )}
        <label className={`${etiquette} sm:col-span-2`}>
          Référence du client
          <input value={v.buyer_reference} onChange={(e) => setV({ ...v, buyer_reference: e.target.value })} className={champ} />
          <span className="font-normal text-encre-douce">Le bon de commande ou la référence que le client demande de citer.</span>
        </label>
        <label className={`${etiquette} sm:col-span-2`}>
          Note sur la facture
          <textarea value={v.note} onChange={(e) => setV({ ...v, note: e.target.value })} rows={2} className={`${champ} py-2`} />
        </label>
      </fieldset>

      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-[var(--color-pole-heroes)] px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {envoi ? "Enregistrement…" : "Enregistrer le brouillon"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// ── Le client : ce que sa fiche dit pour la facture, et sa correction ────────

const LIBELLES_CONTACT: Record<ChampContact, string> = {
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

function FicheClient({ acheteur, onChange }: { acheteur: Acheteur | null; onChange: (a: Acheteur) => void }) {
  const [edition, setEdition] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  if (!acheteur) {
    return (
      <p role="status" className="m-0 text-sm text-texte-discret">
        Chargement de la fiche du client…
      </p>
    );
  }
  const adresseOk = acheteur.adresse_complete || !acheteur.adresse_requise;
  const adresse = acheteur.adresse_complete
    ? [acheteur.street, [acheteur.postal_code, acheteur.city].filter(Boolean).join(" ")].filter(Boolean).join(", ")
    : acheteur.adresse_requise
      ? "incomplète : nécessaire pour émettre"
      : "aucune : facultative pour un particulier";
  const lignes: [string, boolean, string][] = [
    ["TVA", !!acheteur.vat_number, acheteur.vat_number || "pas de n° de TVA : la facture partira par courriel depuis My Semisto"],
    ["Adresse", adresseOk, adresse],
    ["Courriel", !!acheteur.email, acheteur.email || "aucun : nécessaire pour un envoi par courriel"],
  ];
  return (
    <div className="flex flex-col gap-2 rounded-xl bg-fond-vide px-3 py-2.5 text-sm" data-testid="fiche-client">
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {lignes.map(([nom, ok, texte]) => (
          <li key={nom} className={`flex flex-wrap items-baseline gap-2 ${ok ? "text-encre" : "text-warning-800"}`} data-ok={ok}>
            <span aria-hidden="true">{ok ? "✓" : "⚠"}</span>
            <span className="text-xs text-encre-douce">{nom}</span>
            <span className="min-w-0 break-words">{texte}</span>
            <span className="sr-only">{ok ? " (renseigné)" : " (à compléter)"}</span>
          </li>
        ))}
      </ul>
      {edition ? (
        <EditionClient
          acheteur={acheteur}
          onFerme={(maj) => {
            setEdition(false);
            if (maj) onChange(maj);
            requestAnimationFrame(() => declencheur.current?.focus());
          }}
        />
      ) : (
        <button ref={declencheur} type="button" onClick={() => setEdition(true)} className={`${secondaire} self-start`}>
          Modifier la fiche du client
        </button>
      )}
    </div>
  );
}

function EditionClient({ acheteur, onFerme }: { acheteur: Acheteur; onFerme: (maj: Acheteur | null) => void }) {
  const client = useQueryClient();
  const [valeurs, setValeurs] = useState<Record<ChampContact, string>>(() =>
    Object.fromEntries(CHAMPS_CONTACT.map((c) => [c, String(acheteur[c as keyof Acheteur] ?? "")])) as Record<ChampContact, string>,
  );
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [invalides, setInvalides] = useState<Record<string, string[]>>({});
  const idErreurs = useId();
  const premier = useRef<HTMLInputElement>(null);
  const alerte = useRef<HTMLDivElement>(null);
  useEffect(() => premier.current?.focus(), []);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);
  const poser = (cle: ChampContact, valeur: string) => setValeurs((avant) => ({ ...avant, [cle]: valeur }));
  // Une personne (ni organisation, mais un prénom ou un nom) : le registre ne lui pose pas de nom d'entreprise.
  const personne = valeurs.organisation_name.trim() === "" && (valeurs.first_name.trim() !== "" || valeurs.last_name.trim() !== "");
  const enregistrer = (e?: FormEvent) => {
    // Un formulaire dans le formulaire de la facture : l'événement ne remonte pas.
    e?.preventDefault();
    e?.stopPropagation();
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    setInvalides({});
    modifierFournisseur(acheteur.id, valeurs).then(
      () => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        lireAcheteur(String(acheteur.id)).then(
          (a) => onFerme(a),
          () => onFerme(null),
        );
      },
      (err) => {
        setEnvoi(false);
        const r = refusDe(err);
        setInvalides(r.champs ?? {});
        setErreur(messageRefus(r, "La fiche n'a pas pu être enregistrée."));
      },
    );
  };
  return (
    // Ni <form> imbriqué ni envoi de la facture : un groupe, et un bouton qui enregistre la fiche.
    <div role="group" aria-label="Fiche du client" className="flex flex-col gap-2" data-testid="edition-client">
      {erreur && (
        <div ref={alerte} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-3 py-2 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </div>
      )}
      {CHAMPS_CONTACT.map((c, i) => {
        const messages = invalides[c];
        // Le n° de TVA se contrôle à la saisie et va chercher le nom, l'adresse et Peppol au registre (v1 `numero-tva` + `vat-lookup`).
        if (c === "vat_number")
          return (
            <ChampTva
              key={c}
              v={valeurs}
              poser={poser}
              erreurs={invalides}
              personne={personne}
              base="/my/administratif"
              libelle={LIBELLES_CONTACT[c]}
              aide="Le registre TVA européen remplit seulement les champs vides ; ce que tu as saisi reste."
              classeChamp={champ}
              onEntree={enregistrer}
            />
          );
        return (
          <label key={c} className={etiquette}>
            {LIBELLES_CONTACT[c]}
            <input
              ref={i === 0 ? premier : undefined}
              value={valeurs[c]}
              onChange={(e) => setValeurs({ ...valeurs, [c]: e.target.value })}
              onKeyDown={(e) => {
                if (e.key === "Enter") enregistrer(e as unknown as FormEvent);
              }}
              aria-invalid={messages?.length ? true : undefined}
              aria-describedby={messages?.length ? `${idErreurs}-${c}` : undefined}
              className={champ}
            />
            {messages?.length ? (
              <span id={`${idErreurs}-${c}`} className="font-normal text-ton-erreur">
                {messages.join(" ")}
              </span>
            ) : null}
          </label>
        );
      })}
      <p className="m-0 text-xs text-encre-douce">Le n° d'entreprise sert d'adresse Peppol ; vide pour un particulier. Le courriel reçoit la facture quand le client n'est pas sur Peppol.</p>
      <div className="flex gap-2">
        <button type="button" onClick={(e) => enregistrer(e as unknown as FormEvent)} aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white ${focus}`}>
          {envoi ? "Enregistrement…" : "Enregistrer la fiche"}
        </button>
        <button type="button" onClick={() => onFerme(null)} className={secondaire}>
          Annuler
        </button>
      </div>
    </div>
  );
}

// ── Déduire un acompte ───────────────────────────────────────────────────────

function Acomptes({
  contactId,
  inclutTva,
  factureId,
  deja,
  onAjouter,
  onManuel,
}: {
  contactId: string;
  inclutTva: boolean;
  factureId: number | null;
  deja: string[];
  onAjouter: (a: Acompte) => void;
  onManuel: () => void;
}) {
  const [ouvert, setOuvert] = useState(false);
  const [liste, setListe] = useState<Acompte[] | null>(null);
  const [erreur, setErreur] = useState(false);
  const [q, setQ] = useState("");
  const id = useId();
  const declencheur = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!ouvert || !contactId) return;
    setListe(null);
    setErreur(false);
    const ctl = new AbortController();
    lireAcomptes(contactId, inclutTva, factureId, ctl.signal).then(setListe, (e) => {
      if (!ctl.signal.aborted) setErreur(!!e);
    });
    return () => ctl.abort();
  }, [ouvert, contactId, inclutTva, factureId]);

  const filtre = (liste ?? []).filter((a) => !q.trim() || a.name.toLocaleLowerCase("fr").includes(q.trim().toLocaleLowerCase("fr")));
  const fermer = () => {
    setOuvert(false);
    requestAnimationFrame(() => declencheur.current?.focus());
  };
  return (
    <div className="flex flex-col gap-2">
      <button
        ref={declencheur}
        type="button"
        aria-expanded={ouvert}
        aria-controls={id}
        onClick={() => setOuvert((o) => !o)}
        className={`${secondaire} self-start`}
        title="Retrancher un acompte déjà facturé : la TVA de cette facture ne porte plus que sur le solde."
      >
        Déduire un acompte
      </button>
      {ouvert && (
        <div id={id} role="group" aria-label="Quel acompte déduire ?" className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-white p-3" data-testid="panneau-acomptes">
          <p className="m-0 text-xs text-encre-douce">Les recettes déjà enregistrées pour ce client (facture d'acompte, paiement). Le montant est retranché à son taux de TVA.</p>
          {!contactId ? (
            <p className="m-0 text-sm text-encre-douce">Choisis d'abord le client de la facture.</p>
          ) : erreur ? (
            <p role="alert" className="m-0 text-sm text-ton-erreur">
              Impossible de charger les acomptes.
            </p>
          ) : liste === null ? (
            <p role="status" className="m-0 text-sm text-texte-discret">
              Chargement…
            </p>
          ) : (
            <>
              <label className={etiquette}>
                Rechercher une recette
                <input type="search" value={q} onChange={(e) => setQ(e.target.value)} className={champ} />
              </label>
              {filtre.length === 0 ? (
                <p className="m-0 text-sm text-encre-douce">Aucune recette trouvée pour ce client.</p>
              ) : (
                <ul className="m-0 flex max-h-64 list-none flex-col divide-y divide-encre/7 overflow-y-auto p-0">
                  {filtre.map((a) => {
                    const prise = a.lines.some((l) => deja.includes(String(l.advance_revenue_id)));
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
                          disabled={prise || a.lines.length === 0}
                          onClick={() => {
                            onAjouter(a);
                            fermer();
                          }}
                          className={`${secondaire} disabled:opacity-40`}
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
              onManuel();
              fermer();
            }}
            className={`${secondaire} self-start`}
          >
            Saisir l'acompte à la main
          </button>
        </div>
      )}
    </div>
  );
}
