import { useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { useCreerSession, useNouvelleActivite, type FormulaireSession, type NouvelleActivite } from "../../../api/academyNouvelle";
import { ApiError } from "../../../api/client";
import { useMe } from "../../../api/me";
import { Lien } from "../CadreAcademy";
import { ChampRecherche, ChampRechercheMultiple, type Choix } from "./ChampRecherche";

// « Ajouter une activité » (une nouvelle session), d'après l'écran v1
// `/academio/activities/new` et la maquette AcademyNouvelleActivite : le type
// d'abord, puis tout ce qui décrit la session, pré-rempli du gabarit du type
// (dates, lieu, animateur·rices, prix, places), et le lancement de son workflow.
// La création passe par le service v1 ; elle ouvre la page de la session.

const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const carte = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-5 text-[15px] font-bold no-underline ${focus}`;
const champ = `min-h-11 w-full min-w-0 rounded-xl border border-loam-900/25 bg-white px-3 text-[16px] text-loam-900 ${focus}`;
const etiquette = "font-bold text-loam-900";
const aideCls = "m-0 text-sm text-loam-600";
const ACCENT = "var(--color-pole-academy)";

const pluriel = (n: number, un: string, plusieurs: string) => (n > 1 ? plusieurs : un);

export function Nouvelle() {
  const [params, setParams] = useSearchParams();
  const typeLu = Number(params.get("type"));
  const type = Number.isInteger(typeLu) && typeLu > 0 ? typeLu : null;
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const donnees = useNouvelleActivite(type, lentille === true);
  const titre = useRef<HTMLHeadingElement>(null);
  const refuse = lentille === false || (donnees.error instanceof ApiError && donnees.error.status === 403);

  return (
    <div className="flex min-w-0 max-w-[960px] flex-col gap-6">
      <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
        <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
          <li>
            <Link to="/academy" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Academy
            </Link>
          </li>
          <li aria-hidden="true">›</li>
          <li>
            <Link to="/academy" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
              Activités
            </Link>
          </li>
          <li aria-hidden="true">›</li>
          <li>
            <span aria-current="page">Nouvelle activité</span>
          </li>
        </ol>
      </nav>

      <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
        Nouvelle activité
      </h1>

      {refuse ? (
        <div role="alert" className={`${carte} p-6`}>
          <h2 className="m-0 text-xl font-black text-brand-800">Accès réservé</h2>
          <p className="mb-0 mt-2 text-loam-700">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
        </div>
      ) : donnees.data ? (
        <Page
          d={donnees.data}
          chargement={donnees.isPlaceholderData}
          choisirType={(id) => setParams(id ? { type: String(id) } : {}, { replace: true })}
        />
      ) : donnees.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button
            type="button"
            onClick={() => {
              void donnees.refetch().then(() => titre.current?.focus());
            }}
            className={`${bouton} bg-brand-600 text-white`}
          >
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="m-0 text-loam-600">
          Chargement du formulaire…
        </p>
      )}
    </div>
  );
}

function Section({ numero, titre, children, testid }: { numero: number; titre: string; children: ReactNode; testid?: string }) {
  const id = `nouvelle-section-${numero}`;
  return (
    <section aria-labelledby={id} className={`${carte} flex flex-col gap-4 p-5 sm:p-6`} data-testid={testid}>
      <h2 id={id} className="m-0 flex items-center gap-3 text-xl font-black text-loam-900">
        <span aria-hidden="true" className="inline-flex size-8 flex-none items-center justify-center rounded-full bg-encre text-[15px] text-white">
          {numero}
        </span>
        {titre}
      </h2>
      {children}
    </section>
  );
}

function Page({ d, chargement, choisirType }: { d: NouvelleActivite; chargement: boolean; choisirType: (id: number | null) => void }) {
  const types: Choix[] = d.types.map((t) => ({
    id: t.id,
    libelle: t.nom,
    couleur: t.couleur,
    detail: t.etapes > 0 ? `Workflow : ${t.etapes} ${pluriel(t.etapes, "étape", "étapes")}` : "Pas encore de workflow",
  }));
  const f = d.formulaire;
  const typeChoisi = f ? d.types.find((t) => t.id === f.type_id) : undefined;

  const selecteur =
    d.types.length > 0 ? (
      <>
        <ChampRecherche libelle="Type d'activité" options={types} valeur={f?.type_id ?? null} onChange={choisirType} testid="type" />
        {typeChoisi?.description && <p className="m-0 text-loam-700">{typeChoisi.description}</p>}
        <p role="status" className={aideCls}>
          {chargement ? "Chargement du gabarit…" : typeChoisi ? `Prix, places, animateur·rices et workflow sont repris de « ${typeChoisi.nom} ». Tu peux tout ajuster ci-dessous.` : ""}
        </p>
      </>
    ) : (
      <p className="m-0 text-loam-700">Aucun type d'activité pour l'instant.</p>
    );
  const lienType = (
    <Lien url={d.liens.nouveau_type} className={`inline-flex min-h-11 items-center self-start font-bold text-brand-700 underline underline-offset-2 ${focus}`}>
      Ajouter un type d'activité
    </Lien>
  );

  // Le nom suit le type choisi (le gabarit le propose), puis reste à la main.
  const [nom, setNom] = useState(f?.nom ?? "");
  const [typeDuNom, setTypeDuNom] = useState(f?.type_id ?? null);
  // Un nom vide refusé à l'envoi : le champ le dit (aria-invalid) jusqu'à la frappe suivante.
  const [nomManquant, setNomManquant] = useState(false);
  if ((f?.type_id ?? null) !== typeDuNom) {
    setTypeDuNom(f?.type_id ?? null);
    setNom(f?.nom ?? "");
  }

  // La section 1 vit hors du formulaire : changer de type ne la remonte pas, et
  // le focus reste dans le champ qu'on vient d'utiliser.
  return (
    <>
      <Section numero={1} titre="Quel type d'activité ?">
        {selecteur}
        {f && (
          <div className="flex flex-col gap-1">
            <label htmlFor="nouvelle-nom" className={etiquette}>
              Nom de la session
            </label>
            <input
              id="nouvelle-nom"
              type="text"
              form="nouvelle-session"
              required
              aria-required="true"
              value={nom}
              onChange={(e) => {
                setNom(e.target.value);
                setNomManquant(false);
              }}
              aria-invalid={nomManquant || undefined}
              aria-describedby={nomManquant ? "nouvelle-nom-aide nouvelle-nom-erreur" : "nouvelle-nom-aide"}
              className={champ}
            />
            <p id="nouvelle-nom-aide" className={aideCls}>
              Tel qu'il apparaîtra dans Academy et dans le calendrier.
            </p>
            {nomManquant && (
              <p id="nouvelle-nom-erreur" className="m-0 text-sm font-bold text-danger-700">
                {NOM_MANQUANT}
              </p>
            )}
          </div>
        )}
        {lienType}
      </Section>
      {/* Un formulaire par type : en changer reprend le gabarit du nouveau type, comme la v1. */}
      {f && <Formulaire key={f.type_id} d={d} f={f} nom={nom} nomType={typeChoisi?.nom ?? ""} chargement={chargement} signalerNom={() => setNomManquant(true)} />}
    </>
  );
}

const NOM_MANQUANT = "Donne un nom à la session.";

type Rangee = { cle: number; date: string; debut: string; fin: string };

function Formulaire({
  d,
  f,
  nom,
  nomType,
  chargement,
  signalerNom,
}: {
  d: NouvelleActivite;
  f: FormulaireSession;
  nom: string;
  nomType: string;
  chargement: boolean;
  signalerNom: () => void;
}) {
  const navigate = useNavigate();
  const creer = useCreerSession();
  const compteur = useRef(0);
  const nouvelleRangee = (j?: { date: string | null; debut: string; fin: string }): Rangee => ({
    cle: ++compteur.current,
    date: j?.date ?? "",
    debut: j?.debut ?? "09:00",
    fin: j?.fin ?? "17:00",
  });
  const [journees, setJournees] = useState<Rangee[]>(() => (f.journees.length ? f.journees.map(nouvelleRangee) : [nouvelleRangee()]));
  const [lieu, setLieu] = useState<number | null>(f.lieu_id);
  const [animateurs, setAnimateurs] = useState<number[]>(f.animateur_ids);
  const [prix, setPrix] = useState(f.prix ?? "");
  const [acompte, setAcompte] = useState(f.acompte ?? "");
  const [tva, setTva] = useState(f.tva ?? "");
  const [places, setPlaces] = useState(f.places === null ? "" : String(f.places));
  const [inscription, setInscription] = useState(f.inscription);
  const [hebergement, setHebergement] = useState(f.hebergement);
  const [workflow, setWorkflow] = useState(f.lancer_workflow && f.etapes_workflow > 0);
  const [erreurs, setErreurs] = useState<string[]>([]);
  const alerte = useRef<HTMLDivElement>(null);
  const dates = useRef(new Map<number, HTMLInputElement>());
  const ajouterRef = useRef<HTMLButtonElement>(null);
  const occupe = creer.isPending || chargement;

  const majJournee = (cle: number, champ: "date" | "debut" | "fin", valeur: string) =>
    setJournees((js) => js.map((j) => (j.cle === cle ? { ...j, [champ]: valeur } : j)));
  const ajouter = () => {
    const r = nouvelleRangee();
    setJournees((js) => [...js, r]);
    requestAnimationFrame(() => dates.current.get(r.cle)?.focus());
  };
  const retirer = (i: number) => {
    const suivante = journees[i + 1] ?? journees[i - 1];
    setJournees((js) => js.filter((_, k) => k !== i));
    requestAnimationFrame(() => (suivante ? dates.current.get(suivante.cle) : ajouterRef.current)?.focus());
  };

  const montrer = (messages: string[]) => {
    setErreurs(messages);
    requestAnimationFrame(() => alerte.current?.focus());
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    if (!nom.trim()) {
      signalerNom();
      setErreurs([NOM_MANQUANT]);
      requestAnimationFrame(() => document.getElementById("nouvelle-nom")?.focus());
      return;
    }
    creer.mutate(
      {
        training_type_id: f.type_id,
        name: nom,
        training_location_id: lieu,
        price_euros: prix,
        deposit_euros: acompte,
        vat_rate: tva,
        max_participants: places,
        registration_mode: inscription,
        requires_accommodation: hebergement,
        start_workflow: workflow,
        facilitator_ids: animateurs,
        days: journees.map((j) => ({ date: j.date, starts: j.debut, ends: j.fin })),
      },
      {
        onSuccess: (session) => {
          void navigate(session.url.startsWith("/app/") ? session.url.slice(4) : session.url);
        },
        onError: (err) => {
          if (err instanceof ApiError && err.status === 422) {
            const messages = (err.details as { error?: { messages?: string[] } }).error?.messages;
            montrer(messages?.length ? messages : ["Le formulaire n'est pas valide."]);
          } else if (err instanceof ApiError && err.status === 403) {
            montrer(["Tu n'as pas l'accès à l'Academy dans ce hub."]);
          } else {
            montrer(["Impossible de créer l'activité. Réessaie dans un instant."]);
          }
        },
      },
    );
  };

  const lieux: Choix[] = d.lieux.map((l) => ({ id: l.id, libelle: l.nom }));
  const gens: Choix[] = d.animateurs.map((a) => ({ id: a.id, libelle: a.nom }));

  return (
    <form id="nouvelle-session" onSubmit={envoyer} noValidate className="flex min-w-0 flex-col gap-5" data-testid="formulaire">
      {erreurs.length > 0 && (
        <div ref={alerte} tabIndex={-1} role="alert" className="rounded-2xl bg-danger-50 p-4 text-danger-700 focus:outline-2 focus:outline-danger-500" data-testid="erreurs">
          <p className="m-0 font-bold">L'activité n'a pas été créée :</p>
          <ul className="m-0 mt-1 pl-5">
            {erreurs.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <Section numero={2} titre="Dates et lieu" testid="journees">
        <p className={aideCls}>Une ligne par journée. Les journées qui se suivent forment un module.</p>
        <ol className="m-0 flex list-none flex-col gap-3 p-0">
          {journees.map((j, i) => (
            <li key={j.cle}>
              <fieldset className="m-0 grid grid-cols-2 items-end gap-3 rounded-2xl border border-loam-900/10 p-3 sm:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)_minmax(0,1fr)_auto]">
                <legend className="px-1 text-sm font-bold text-loam-700">Journée {i + 1}</legend>
                <label className="col-span-2 flex min-w-0 flex-col gap-1 sm:col-span-1">
                  <span className="text-sm text-loam-700">Date</span>
                  <input
                    ref={(el) => {
                      if (el) dates.current.set(j.cle, el);
                      else dates.current.delete(j.cle);
                    }}
                    type="date"
                    value={j.date}
                    onChange={(e) => majJournee(j.cle, "date", e.target.value)}
                    className={champ}
                    data-testid="journee-date"
                  />
                </label>
                <label className="flex min-w-0 flex-col gap-1">
                  <span className="text-sm text-loam-700">Début</span>
                  <input type="time" value={j.debut} onChange={(e) => majJournee(j.cle, "debut", e.target.value)} className={champ} />
                </label>
                <label className="flex min-w-0 flex-col gap-1">
                  <span className="text-sm text-loam-700">Fin</span>
                  <input type="time" value={j.fin} onChange={(e) => majJournee(j.cle, "fin", e.target.value)} className={champ} />
                </label>
                {journees.length > 1 && (
                  <button
                    type="button"
                    onClick={() => retirer(i)}
                    aria-label={`Retirer cette journée ${i + 1}`}
                    className={`col-span-2 inline-flex min-h-11 items-center justify-center rounded-full px-3 text-sm font-bold text-loam-700 hover:bg-loam-900/5 sm:col-span-1 ${focus}`}
                  >
                    Retirer cette journée
                  </button>
                )}
              </fieldset>
            </li>
          ))}
        </ol>
        <button
          ref={ajouterRef}
          type="button"
          onClick={ajouter}
          className={`inline-flex min-h-11 items-center self-start rounded-full border border-dashed border-loam-900/30 px-4 font-bold text-loam-800 hover:bg-loam-900/5 ${focus}`}
        >
          + Ajouter une journée
        </button>
        <ChampRecherche libelle="Lieu" options={lieux} valeur={lieu} onChange={setLieu} vide="À définir" testid="lieu" />
      </Section>

      <Section numero={3} titre="Animateur·rices">
        <ChampRechercheMultiple libelle="Animateur·rices" options={gens} valeurs={animateurs} onChange={setAnimateurs} aide="Repris du type d'activité ; modifiable." testid="animateurs" />
      </Section>

      <Section numero={4} titre="Prix et places">
        <div className="grid gap-4 sm:grid-cols-3">
          <Nombre id="nouvelle-prix" libelle="Prix (€)" valeur={prix} onChange={setPrix} pas="0.01" />
          <Nombre id="nouvelle-acompte" libelle="Acompte (€)" valeur={acompte} onChange={setAcompte} pas="0.01" aide="Vide = paiement intégral à l'inscription." />
          <Nombre id="nouvelle-tva" libelle="Taux de TVA (%)" valeur={tva} onChange={setTva} pas="0.01" />
        </div>
        <p className={aideCls}>Le prix de base de la session. Les autres tarifs et les packs se règlent ensuite dans ses réglages.</p>
        <div className="grid gap-4 sm:grid-cols-3">
          <Nombre id="nouvelle-places" libelle="Places" valeur={places} onChange={setPlaces} pas="1" aide="0 = illimité" />
          <div className="flex min-w-0 flex-col gap-1 sm:col-span-2">
            <label htmlFor="nouvelle-inscription" className={etiquette}>
              Inscription
            </label>
            <select id="nouvelle-inscription" value={inscription} onChange={(e) => setInscription(e.target.value)} className={champ}>
              {d.modes_inscription.map((m) => (
                <option key={m.cle} value={m.cle}>
                  {m.libelle}
                </option>
              ))}
            </select>
          </div>
        </div>
        <label className="flex min-h-11 items-center gap-3 text-loam-900">
          <input type="checkbox" checked={hebergement} onChange={(e) => setHebergement(e.target.checked)} className="size-5 flex-none accent-brand-600" />
          Hébergement requis
        </label>
      </Section>

      <Section numero={5} titre="Workflow" testid="workflow">
        {f.etapes_workflow > 0 ? (
          <label className="flex min-h-11 items-start gap-3 text-loam-900">
            <input type="checkbox" checked={workflow} onChange={(e) => setWorkflow(e.target.checked)} className="mt-1 size-5 flex-none accent-brand-600" />
            <span>
              <span className="block font-bold">Lancer le workflow dès la création</span>
              <span className="block text-loam-700">
                {f.etapes_workflow > 1
                  ? `Les ${f.etapes_workflow} étapes prévues pour « ${nomType} » seront datées d'après les journées de la session : tâches, emails et événements partiront à leur date.`
                  : `La seule étape prévue pour « ${nomType} » sera datée d'après les journées de la session.`}
              </span>
            </span>
          </label>
        ) : (
          <p className="m-0 text-loam-700">« {nomType} » n'a pas encore de workflow. Tu pourras le lancer plus tard depuis l'onglet Workflow de la session.</p>
        )}
      </Section>

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe} className={`${bouton} bg-encre text-white ${occupe ? "cursor-progress opacity-70" : ""}`} data-testid="creer">
          Créer l'activité
        </button>
        <Link to="/academy" className={`${bouton} border border-loam-900/20 text-loam-900`}>
          Annuler
        </Link>
        <span role="status" className="text-loam-600">
          {creer.isPending ? "Création de l'activité…" : ""}
        </span>
      </div>
    </form>
  );
}

function Nombre({ id, libelle, valeur, onChange, pas, aide }: { id: string; libelle: string; valeur: string; onChange: (v: string) => void; pas: string; aide?: string }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {libelle}
      </label>
      <input
        id={id}
        type="number"
        inputMode="decimal"
        min={0}
        step={pas}
        value={valeur}
        onChange={(e) => onChange(e.target.value)}
        aria-describedby={aide ? `${id}-aide` : undefined}
        className={champ}
      />
      {aide && (
        <p id={`${id}-aide`} className={aideCls}>
          {aide}
        </p>
      )}
    </div>
  );
}
