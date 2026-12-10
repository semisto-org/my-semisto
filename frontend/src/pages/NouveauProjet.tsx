import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { useCreerDepuisModele, useCreerProjet, useFormulaireNouveauProjet, type FormulaireNouveauProjet } from "../api/newProject";
import { useAnnouncer } from "../lib/announce";
import { aide, bouton, carte, champ, etiquette, focus, lienDiscret, useAlerte } from "./projet/ecriture";

// « Nouveau projet », d'après la v1 : le formulaire `projects/new` (nom, type,
// timesheets, outils à activer) et « Créer depuis un template » de la liste
// des projets (un modèle actif du hub, le nom du nouveau projet). Pas de
// description à la création : elle se renseigne ensuite, comme en v1.
// Le projet naît dans le hub courant ; je le dis quand j'en ai plusieurs.

const erreurDeChamp = "m-0 text-sm font-bold text-red-700";
const RETOUR = "/projets";

const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

type Mode = "vierge" | "modele";

const entierPositif = (v: string | null) => {
  const n = Number(v);
  return Number.isInteger(n) && n > 0 ? n : null;
};

// L'adresse peut déjà décider : `hub` (où naît le projet), `type` (le type du formulaire : « Nouveau
// jardin-forêt » depuis Conceptio, `projects#new?kind=` en v1) et `modele` (« créer à partir d'un
// modèle » de la liste des projets). Un type ou un modèle inconnu du hub retombe sur le défaut.
export function NouveauProjet() {
  const [params] = useSearchParams();
  const hubId = entierPositif(params.get("hub"));
  const requete = useFormulaireNouveauProjet(hubId);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const f = requete.data;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={RETOUR} className={`inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Projets
        </Link>
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-brand-600 focus:outline-none">
        Nouveau projet
      </h1>
      {f ? (
        <Formulaire f={f} typeDemande={params.get("type")} modeleDemande={entierPositif(params.get("modele"))} />
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => h1.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="text-loam-500">
          Chargement du formulaire…
        </p>
      )}
    </div>
  );
}

function Formulaire({ f, typeDemande, modeleDemande }: { f: FormulaireNouveauProjet; typeDemande: string | null; modeleDemande: number | null }) {
  const ids = useId();
  const modeleConnu = modeleDemande !== null && f.modeles.some((m) => m.id === modeleDemande);
  const [mode, setMode] = useState<Mode>(modeleConnu ? "modele" : "vierge");
  const avecModeles = f.modeles.length > 0;

  return (
    <>
      {f.plusieurs_hubs && (
        <p className="m-0 text-loam-700">
          Le projet sera créé dans le hub <strong className="[overflow-wrap:anywhere]">{f.hub.name}</strong>.
        </p>
      )}
      {avecModeles && (
        <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
          <legend className={`${etiquette} mb-2`}>Partir de</legend>
          <div className="flex flex-wrap gap-2">
            {(
              [
                ["vierge", "Un projet vierge"],
                ["modele", "Un modèle du hub"],
              ] as [Mode, string][]
            ).map(([m, libelle]) => (
              <label
                key={m}
                className={`inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-lg border px-3 text-[15px] font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-brand-600 ${mode === m ? "border-brand-600 bg-brand-50 text-brand-800" : "border-loam-900/15 bg-white text-loam-800"}`}
              >
                <input type="radio" name={`${ids}-mode`} value={m} checked={mode === m} onChange={() => setMode(m)} className="h-5 w-5 accent-brand-600" />
                {libelle}
              </label>
            ))}
          </div>
        </fieldset>
      )}
      {mode === "vierge" || !avecModeles ? <ProjetVierge f={f} typeDemande={typeDemande} /> : <DepuisUnModele f={f} modeleDemande={modeleConnu ? modeleDemande : null} />}
    </>
  );
}

// Les erreurs du serveur, dites dans la langue de l'écran.
const refus = (e: unknown, defaut: string) => {
  if (!(e instanceof ApiError)) return defaut;
  if (e.code === "not_found") return "Ce modèle n'existe plus dans ce hub. Recharge la page pour revoir la liste.";
  if (e.code === "insufficient_scope" || e.code === "forbidden") return "Tu n'as pas accès aux projets de ce hub.";
  const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
  return messages?.length ? `${defaut} ${messages.join(" ")}` : defaut;
};

function ProjetVierge({ f, typeDemande }: { f: FormulaireNouveauProjet; typeDemande: string | null }) {
  const ids = useId();
  const navigate = useNavigate();
  const creer = useCreerProjet();
  const champNom = useRef<HTMLInputElement>(null);
  const [nom, setNom] = useState("");
  const typeDeDepart = typeDemande && f.types.some((t) => t.value === typeDemande) ? typeDemande : f.type_par_defaut;
  const [type, setType] = useState(typeDeDepart);
  // La case suit le type tant qu'on n'y a pas touché (un design naît pointable).
  const [timesheets, setTimesheets] = useState(f.types_avec_timesheets.includes(typeDeDepart));
  const [caseTouchee, setCaseTouchee] = useState(false);
  const [outils, setOutils] = useState<string[]>(() => f.outils.map((o) => o.kind));
  const [erreurNom, setErreurNom] = useState<string | null>(null);
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const occupe = creer.isPending;

  // Le focus va au champ refusé, une fois par tentative.
  useEffect(() => {
    if (nErreurs > 0) champNom.current?.focus();
  }, [nErreurs]);

  const choisirType = (t: string) => {
    setType(t);
    if (!caseTouchee) setTimesheets(f.types_avec_timesheets.includes(t));
  };

  const envoyer = () => {
    if (occupe) return;
    setAlerte(null);
    if (!nom.trim()) {
      setErreurNom("Donne un nom à ton projet.");
      setNErreurs((n) => n + 1);
      return;
    }
    setErreurNom(null);
    creer.mutate(
      { hubId: f.hub.id, name: nom.trim(), kind: type, time_tracking_enabled: timesheets, tools: [...outils, ...f.outils_toujours] },
      {
        onSuccess: (r) => navigate(`/projets/${r.project.id}`, { state: { annonce: "Projet créé." } }),
        onError: (e) => setAlerte(refus(e, "Le projet n'a pas pu être créé. Ta saisie est gardée.")),
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        envoyer();
      }}
      className={`${carte} flex flex-col gap-5`}
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={etiquette}>
          Nom
        </label>
        <input
          ref={champNom}
          id={`${ids}-nom`}
          type="text"
          value={nom}
          onChange={(e) => setNom(e.target.value)}
          readOnly={occupe}
          aria-invalid={erreurNom ? true : undefined}
          aria-describedby={erreurNom ? `${ids}-nom-erreur` : undefined}
          className={champ}
        />
        {erreurNom && (
          <p key={nErreurs} id={`${ids}-nom-erreur`} role="alert" className={erreurDeChamp}>
            {erreurNom}
          </p>
        )}
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-type`} className={etiquette}>
          Type
        </label>
        <select id={`${ids}-type`} value={type} onChange={(e) => choisirType(e.target.value)} className={champ}>
          {f.types.map((t) => (
            <option key={t.value} value={t.value}>
              {t.label}
            </option>
          ))}
        </select>
        <p className={aide}>Une formation se crée depuis Academy.</p>
      </div>

      <label className="flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-loam-800">
        <input
          type="checkbox"
          checked={timesheets}
          onChange={(e) => (setTimesheets(e.target.checked), setCaseTouchee(true))}
          className={`h-5 w-5 flex-none accent-brand-600 ${focus}`}
        />
        Ce projet doit avoir des timesheets
      </label>

      {f.outils.length > 0 && (
        <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
          <legend className={`${etiquette} mb-2`}>Outils à activer</legend>
          <div className="grid grid-cols-1 gap-2 min-[400px]:grid-cols-2 sm:grid-cols-3">
            {f.outils.map((o) => (
              <label
                key={o.kind}
                className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-800 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-brand-600 hover:bg-loam-50"
              >
                <input
                  type="checkbox"
                  checked={outils.includes(o.kind)}
                  onChange={(e) => setOutils((s) => (e.target.checked ? [...s, o.kind] : s.filter((k) => k !== o.kind)))}
                  className="h-5 w-5 flex-none accent-brand-600"
                />
                <span className="min-w-0 [overflow-wrap:anywhere]">{o.label}</span>
              </label>
            ))}
          </div>
          <p className={aide}>Le calendrier s'installe toujours. D'autres outils s'ajoutent ensuite depuis le projet.</p>
        </fieldset>
      )}

      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {occupe ? "Création…" : "Créer le projet"}
        </button>
        <Link to={RETOUR} className={lienDiscret}>
          Annuler
        </Link>
      </div>
    </form>
  );
}

function DepuisUnModele({ f, modeleDemande }: { f: FormulaireNouveauProjet; modeleDemande: number | null }) {
  const ids = useId();
  const navigate = useNavigate();
  const creer = useCreerDepuisModele();
  const champRecherche = useRef<HTMLInputElement>(null);
  const [recherche, setRecherche] = useState("");
  const [choisi, setChoisi] = useState<number | null>(modeleDemande);
  const [nom, setNom] = useState("");
  const [erreurModele, setErreurModele] = useState<string | null>(null);
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [annonce, annoncer] = useAnnouncer();
  const occupe = creer.isPending;

  const motif = recherche.trim();
  const visibles = useMemo(() => {
    const m = plat(motif);
    return f.modeles.filter((x) => !m || plat(x.name).includes(m));
  }, [f.modeles, motif]);
  const modele = f.modeles.find((x) => x.id === choisi) ?? null;

  // Pendant une recherche, le nombre trouvé est dit.
  useEffect(() => {
    if (!motif) return;
    annoncer(visibles.length === 0 ? `Aucun modèle ne correspond à « ${motif} ».` : `${visibles.length} modèle${visibles.length > 1 ? "s" : ""}.`);
  }, [motif, visibles.length, annoncer]);

  // Le focus va au premier modèle proposé (ou à la recherche), une fois par tentative.
  useEffect(() => {
    if (nErreurs === 0) return;
    const premier = document.querySelector<HTMLInputElement>(`input[name="${CSS.escape(`${ids}-modele`)}"]`);
    (premier ?? champRecherche.current)?.focus();
  }, [nErreurs, ids]);

  const envoyer = () => {
    if (occupe) return;
    setAlerte(null);
    if (!modele) {
      setErreurModele("Choisis le modèle dont partir.");
      setNErreurs((n) => n + 1);
      return;
    }
    setErreurModele(null);
    creer.mutate(
      { hubId: f.hub.id, template_id: modele.id, name: nom.trim() },
      {
        onSuccess: (r) => navigate(`/projets/${r.project.id}`, { state: { annonce: `Projet créé depuis le modèle « ${modele.name} ».` } }),
        onError: (e) => setAlerte(refus(e, "Le projet n'a pas pu être créé. Ta saisie est gardée.")),
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        envoyer();
      }}
      className={`${carte} flex flex-col gap-5`}
    >
      <fieldset aria-describedby={erreurModele ? `${ids}-modele-erreur` : undefined} className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
        <legend className={`${etiquette} mb-2`}>Modèle</legend>
        <label className="flex flex-col gap-1">
          <span className="sr-only">Chercher un modèle</span>
          <input
            ref={champRecherche}
            type="search"
            value={recherche}
            onChange={(e) => setRecherche(e.target.value)}
            placeholder="Chercher un modèle"
            className={champ}
          />
        </label>
        <p role="status" className="sr-only">
          {annonce}
        </p>
        {visibles.length === 0 ? (
          <p className="m-0 text-loam-700">Aucun modèle ne correspond à « {motif} ».</p>
        ) : (
          <ul className="m-0 flex max-h-80 list-none flex-col gap-1 overflow-y-auto p-0.5">
            {visibles.map((x) => (
              <li key={x.id}>
                <label
                  className={`flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border px-3 text-[15px] has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-brand-600 ${choisi === x.id ? "border-brand-600 bg-brand-50 font-bold text-brand-800" : "border-loam-900/15 bg-white text-loam-800"}`}
                >
                  <input
                    type="radio"
                    name={`${ids}-modele`}
                    value={x.id}
                    checked={choisi === x.id}
                    onChange={() => (setChoisi(x.id), setErreurModele(null))}
                    aria-invalid={erreurModele ? true : undefined}
                    aria-describedby={erreurModele ? `${ids}-modele-erreur` : undefined}
                    className="h-5 w-5 flex-none accent-brand-600"
                  />
                  <span className="min-w-0 [overflow-wrap:anywhere]">{x.name}</span>
                </label>
              </li>
            ))}
          </ul>
        )}
        {erreurModele && (
          <p key={nErreurs} id={`${ids}-modele-erreur`} role="alert" className={erreurDeChamp}>
            {erreurModele}
          </p>
        )}
      </fieldset>

      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={etiquette}>
          Nom du nouveau projet
        </label>
        <input
          id={`${ids}-nom`}
          type="text"
          value={nom}
          onChange={(e) => setNom(e.target.value)}
          readOnly={occupe}
          aria-describedby={`${ids}-nom-aide`}
          className={champ}
        />
        <p id={`${ids}-nom-aide`} className={aide}>
          {modele ? `Laissé vide, il s'appellera « ${modele.name} (copie) ».` : "Laissé vide, il prendra le nom du modèle suivi de « (copie) »."}
        </p>
      </div>

      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {occupe ? "Création…" : "Créer depuis le modèle"}
        </button>
        <Link to={RETOUR} className={lienDiscret}>
          Annuler
        </Link>
      </div>
    </form>
  );
}
