import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import {
  apercuModele,
  enregistrerModele,
  reinitialiserModele,
  texteRefus,
  useModele,
  useModeles,
  type Apercu,
  type FicheModele,
  type ListeModeles,
  type PerimetreModele,
} from "../../api/administratifFactures";
import { messageRefus, refusDe } from "../../api/administratif";
import { RichText } from "../../components/RichText";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { EditeurRiche } from "../messagerie/EditeurRiche";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { Fermer, OuvrirDetail, avec as avecBase, lien } from "./PiecesCommunes";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import { Tiroir } from "../../ui/Tiroir";

// v2 : le message des factures envoyées par courriel (v1 `administratio/invoice-emails`),
// par structure et par pôle. Une ligne par structure (son message général) et
// par pôle actif (son message propre, sinon celui de la structure, sinon le
// texte par défaut). Le message se modifie dans le tiroir (objet, texte riche
// avec des {variables} remplacées à l'envoi, aperçu sur la dernière facture
// émise du périmètre ou une facture fictive) ; « Revenir au message par défaut »
// le supprime.

const BASE = "/administratif/modeles-factures";
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(BASE, params, changements);

const VARIABLES: Record<string, string> = {
  document: "« Facture 39 » ou « Note de crédit 40 »",
  client: "le nom du client",
  type: "« facture » ou « note de crédit »",
  numero: "le numéro",
  objet: "l'objet de la facture",
  montant: "le total TVAC",
  echeance: "la date d'échéance",
  paiement: "la phrase de paiement (échéance, IBAN, communication), vide pour une note de crédit",
  iban: "l'IBAN de la structure",
  communication: "la communication structurée",
  structure: "le nom de la structure",
  pole: "le pôle de la facture",
};

export function ModelesFactures() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useModeles(params, lentille === true);
  const structure = Number(params.get("structure")) || null;
  const pole = Number(params.get("pole")) || null;
  const [annonce, setAnnonce] = useState("");
  const fermer = () => naviguer(avec(params, { structure: null, pole: null }), { replace: true });

  return (
    <CadreAdministratif
      titre="Message des factures"
      ecran="structures"
      lentille={lentille}
      requete={requete}
      nonFiltre
      sousTitre={() => "Le message qui accompagne une facture envoyée par courriel (client hors Peppol). Un pôle peut avoir le sien ; sinon, celui de la structure ; sinon, le texte par défaut."}
      actions={() => (
        <Link to="/administratif/factures" className={`${bouton} border border-encre/10 bg-white text-encre`}>
          Toutes les factures
        </Link>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4">
          <p role="status" className="sr-only" data-testid="annonce">
            {annonce}
          </p>
          {l.structures.map((s) => (
            <section key={s.id} aria-labelledby={`structure-${s.id}`} className={`${carte} p-4`}>
              <h2 id={`structure-${s.id}`} className="m-0 mb-2 text-base font-black text-encre">
                {s.nom}
              </h2>
              <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
                <Ligne libelle={`Toutes les factures de ${s.nom}`} etat={s.modele ? "Message propre" : "Texte par défaut"} vers={avec(params, { structure: String(s.id), pole: null })} nom={s.nom} />
                {s.poles.map((p) => (
                  <Ligne
                    key={p.id}
                    libelle={`Factures du pôle ${p.nom}`}
                    etat={p.modele ? "Message propre" : s.modele ? "Message de la structure" : "Texte par défaut"}
                    vers={avec(params, { structure: String(s.id), pole: String(p.id) })}
                    nom={p.nom}
                  />
                ))}
              </ul>
            </section>
          ))}
          {structure !== null && (
            <TiroirModele
              key={`${structure}-${pole}`}
              liste={l}
              structure={structure}
              pole={pole}
              annoncer={setAnnonce}
              onFermer={fermer}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

function Ligne({ libelle, etat, vers, nom }: { libelle: string; etat: string; vers: string; nom: string }) {
  return (
    <li className="flex flex-wrap items-center justify-between gap-2 py-1">
      <span className="min-w-0 text-[15px] text-encre">{libelle}</span>
      <span className="flex items-center gap-2">
        <span className="rounded-full bg-fond-vide px-2 py-0.5 text-xs font-bold text-encre-douce">{etat}</span>
        <OuvrirDetail to={vers} nom={`message de ${nom}`} />
      </span>
    </li>
  );
}

function nomDuPerimetre(liste: ListeModeles, structure: number, pole: number | null): { nom: string; modele: PerimetreModele["modele"] } {
  const s = liste.structures.find((x) => x.id === structure);
  const p = pole ? s?.poles.find((x) => x.id === pole) : null;
  return { nom: p ? `${s?.nom} · ${p.nom}` : (s?.nom ?? "Message"), modele: (p ?? s)?.modele ?? null };
}

function TiroirModele({ liste, structure, pole, annoncer, onFermer }: { liste: ListeModeles; structure: number; pole: number | null; annoncer: (t: string) => void; onFermer: () => void }) {
  const titreId = useId();
  const requete = useModele(structure, pole);
  const { nom } = nomDuPerimetre(liste, structure, pole);
  return (
    <Tiroir titreId={titreId} onFermer={onFermer}>
      <div className="flex flex-col">
        <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
          <h2 id={titreId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Message : {nom}
          </h2>
          <Fermer onFermer={onFermer} />
        </header>
        {requete.data ? (
          <Editeur modele={requete.data} liste={liste} structure={structure} pole={pole} annoncer={annoncer} onFermer={onFermer} />
        ) : (
          <p role={requete.isError ? "alert" : "status"} className="m-0 px-6 py-5 text-texte-discret">
            {requete.isError ? "Impossible de charger ce message." : "Chargement…"}
          </p>
        )}
      </div>
    </Tiroir>
  );
}

function Editeur({
  modele,
  liste,
  structure,
  pole,
  annoncer,
  onFermer,
}: {
  modele: FicheModele;
  liste: ListeModeles;
  structure: number;
  pole: number | null;
  annoncer: (t: string) => void;
  onFermer: () => void;
}) {
  const client = useQueryClient();
  const uid = useId();
  const [objet, setObjet] = useState(modele.subject);
  const corps = useRef(modele.body);
  const [apercu, setApercu] = useState<Apercu>(modele.apercu);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [invalides, setInvalides] = useState<Record<string, string[]>>({});
  const [reinit, setReinit] = useState(false);
  const alerte = useRef<HTMLDivElement>(null);
  const reinitBouton = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);
  const { modele: propre } = nomDuPerimetre(liste, structure, pole);

  const relire = () => client.invalidateQueries({ queryKey: ["administratif"] });
  const enregistrer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    setInvalides({});
    enregistrerModele(structure, pole, objet, corps.current).then(
      () => {
        annoncer("Message enregistré.");
        void relire().then(onFermer);
      },
      (err) => {
        setEnvoi(false);
        const r = refusDe(err);
        setInvalides(r.champs ?? {});
        setErreur(messageRefus(r, "Le message n'a pas pu être enregistré."));
      },
    );
  };
  const reinitialiser = () => {
    setEnvoi(true);
    reinitialiserModele(structure, pole).then(
      () => {
        annoncer("Message supprimé : le message plus général s'applique.");
        void relire().then(onFermer);
      },
      (err) => {
        setEnvoi(false);
        setReinit(false);
        setErreur(texteRefus(err, "Le message n'a pas pu être supprimé."));
      },
    );
  };
  const actualiser = () => {
    apercuModele(structure, pole, objet, corps.current).then(setApercu, (err) => setErreur(texteRefus(err, "L'aperçu n'a pas pu être calculé.")));
  };

  return (
    <form onSubmit={enregistrer} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="edition-modele">
      {erreur && (
        <div ref={alerte} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </div>
      )}
      <label className={etiquette}>
        Objet
        <input
          value={objet}
          onChange={(e) => setObjet(e.target.value)}
          required
          aria-invalid={invalides.subject?.length ? true : undefined}
          aria-describedby={invalides.subject?.length ? `${uid}-objet-erreur` : undefined}
          className={champ}
        />
        {invalides.subject?.length ? (
          <span id={`${uid}-objet-erreur`} className="font-normal text-alerte">
            {invalides.subject.join(" ")}
          </span>
        ) : null}
      </label>
      <div className="flex flex-col gap-1">
        <span id={`${uid}-corps`} className="text-xs font-bold text-texte-discret">
          Message
        </span>
        <div className="rounded-lg border border-filet-champ bg-white">
          <EditeurRiche id={`${uid}-editeur`} label="Message" labelledBy={`${uid}-corps`} initial={modele.body} onChange={(html) => (corps.current = html)} />
        </div>
      </div>
      <details className="rounded-xl border border-encre/7 p-3 text-sm">
        <summary className={`inline-flex min-h-11 cursor-pointer items-center font-bold text-encre ${focus}`}>Variables</summary>
        <p className="mb-2 mt-1 text-xs text-encre-douce">Écris-les entre accolades : elles sont remplacées à l'envoi.</p>
        <dl className="m-0 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1">
          {liste.variables.map((v) => (
            <div key={v} className="contents">
              <dt className="font-mono text-xs text-encre">{`{${v}}`}</dt>
              <dd className="m-0 text-xs text-encre-douce">{VARIABLES[v] ?? ""}</dd>
            </div>
          ))}
        </dl>
      </details>
      <section aria-labelledby={`${uid}-apercu`} className="flex flex-col gap-2 rounded-xl bg-fond-vide p-4" data-testid="apercu">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h3 id={`${uid}-apercu`} className="m-0 text-sm font-black text-encre">
            Aperçu
          </h3>
          <button type="button" onClick={actualiser} className={secondaire}>
            Actualiser l'aperçu
          </button>
        </div>
        <p className="m-0 text-xs text-encre-douce">{apercu.facture ? `Avec ${apercu.facture}.` : "Avec la dernière facture émise de ce périmètre, ou une facture fictive."}</p>
        <p className="m-0 text-sm">
          <strong>Objet : </strong>
          <span data-testid="apercu-objet">{apercu.subject}</span>
        </p>
        <RichText html={apercu.html} className="text-sm" data-testid="apercu-corps" />
      </section>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-[var(--color-pole-heroes)] px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {envoi ? "Enregistrement…" : "Enregistrer le message"}
        </button>
        <button type="button" onClick={onFermer} className={secondaire}>
          Annuler
        </button>
      </div>
      {propre &&
        (reinit ? (
          <ConfirmationEnLigne
            texte="Supprimer ce message propre ? Les factures reprendront le message plus général."
            libelle="Revenir au message par défaut"
            danger
            envoi={envoi}
            onConfirmer={reinitialiser}
            onAnnuler={() => {
              setReinit(false);
              requestAnimationFrame(() => reinitBouton.current?.focus());
            }}
            testId="confirmer-reinitialisation"
          />
        ) : (
          <button ref={reinitBouton} type="button" onClick={() => setReinit(true)} className={`inline-flex min-h-11 items-center self-start text-sm font-bold text-ton-erreur underline ${focus}`}>
            Revenir au message par défaut
          </button>
        ))}
      <Link to="/administratif/factures" className={`inline-flex min-h-11 items-center self-start text-sm ${lien}`}>
        Toutes les factures
      </Link>
    </form>
  );
}
