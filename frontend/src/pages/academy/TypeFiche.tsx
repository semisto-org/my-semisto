import { useId, useMemo, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  euros,
  lignesPacks,
  lignesTarifs,
  useCreerType,
  useFicheType,
  useModifierType,
  useSupprimerType,
  type FicheType,
  type GabaritType,
  type ModeleCouts,
} from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { versSaisieCourte } from "../../lib/montantSaisi";
import { EditeurRiche } from "../messagerie/EditeurRiche";
import { envoyerFichier } from "../../api/envoiDirect";
import { pageV1DuType } from "../../lib/v1";
import { assainir, corpsGardable } from "../messagerie/riche";
import { ACCENT, AccesReserve, Ariane, bouton, carte, ErreurChargement, focus, Introuvable, Lien } from "./Entete";

// La fiche d'un type d'activité, d'après l'écran v1 `/academio/types/:id/edit`
// (« Gabarit du type d'activité ») : nom, description, notes internes, page
// web, question d'inscription, Semisto Experience, couleur, le prix de base et
// les autres tarifs, les packs, les formateur·rices et les emails automatiques
// par défaut. Tout s'enregistre d'un bouton (PATCH /academio/types/:id). Le
// modèle de coûts se lit ici et se règle dans l'écran des coûts (`/academy/types/:id/couts`) ; supprimer le type
// annonce son prix (les sessions qui le perdent), comme en v1.

const champ = `min-h-11 w-full rounded-xl border border-loam-900/20 bg-white px-3 text-[15px] text-loam-900 ${focus}`;
const etiquette = "text-sm font-bold text-loam-800";
const aide = "m-0 text-sm text-loam-600";

type LigneTarif = { cle: number; libelle: string; prix: string; acompte: string; places: string };
type LignePack = { cle: number; nom: string; prix: string; acompte: string };

// Le texte d'un champ que l'éditeur sans pièces ni tableaux ne sait pas relire
// (hébergement, repas, note interne : ni image, ni tableau, ni filet). Des notes
// qui en portent (ou que l'assainissement changerait) se lisent ici, sans repartir
// dans l'enregistrement. Les notes d'un type, d'un contact et les messages d'un
// workflow, eux, passent par `corpsGardable` : l'éditeur y garde tout.
const RICHE = /<(action-text-attachment|img|figure|table|hr)\b/i;
export function notesEditables(html: string): boolean {
  if (!html.trim()) return true;
  if (RICHE.test(html)) return false;
  const lu = new DOMParser().parseFromString(`<body>${html}</body>`, "text/html").body.innerHTML;
  return assainir(html) === lu;
}

let compteur = 0;
const nouvelleCle = () => ++compteur;

export function TypeFiche() {
  const { id: brut } = useParams();
  const id = Number(brut);
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const fiche = useFicheType(id, lentille === true && Number.isInteger(id));
  const titre = useRef<HTMLHeadingElement>(null);
  // Ouverte depuis la page de l'activité (« Modifier la fiche », v1 `?retour=activite`) : le fil, « Annuler »
  // et l'enregistrement y ramènent ; sinon, comme la v1, au catalogue.
  const [recherche] = useSearchParams();
  const depuisActivite = recherche.get("retour") === "activite";
  const retour = depuisActivite ? `/academy/types/${id}/sessions` : "/academy/types";

  const refuse = lentille === false || (fiche.error instanceof ApiError && fiche.error.status === 403);
  const absent = !Number.isInteger(id) || (fiche.error instanceof ApiError && fiche.error.status === 404);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6">
      <Ariane
        miettes={[
          { libelle: "Academy", vers: "/academy" },
          depuisActivite
            ? { libelle: fiche.data?.nom ?? "Activité", vers: retour }
            : { libelle: "Types d'activité", vers: "/academy/types" },
          { libelle: depuisActivite ? "Gabarit du type d'activité" : (fiche.data?.nom ?? "Type d'activité") },
        ]}
      />
      {refuse ? (
        <AccesReserve />
      ) : absent ? (
        <Introuvable retour="/academy/types" />
      ) : fiche.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement du type d'activité…
        </p>
      ) : fiche.isError ? (
        <ErreurChargement quoi="le type d'activité" reessayer={() => void fiche.refetch()} />
      ) : (
        <>
          <header className="flex flex-col gap-2">
            <p className="m-0 flex items-center gap-2 text-xs font-bold uppercase tracking-[0.13em] text-loam-600">
              <span aria-hidden="true" className="inline-block h-2.5 w-2.5 rounded-full" style={{ background: fiche.data.couleur }} />
              Gabarit du type d'activité
            </p>
            <h1 ref={titre} tabIndex={-1} className="m-0 break-words text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight focus:outline-none" style={{ color: ACCENT }}>
              {fiche.data.nom}
            </h1>
            <ul className="m-0 flex list-none flex-wrap gap-x-4 p-0">
              <li>
                <Link to={fiche.data.liens.workflow} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                  {fiche.data.etapes > 0 ? `Workflow, ${fiche.data.etapes} étape${fiche.data.etapes > 1 ? "s" : ""}` : "Workflow à définir"}
                </Link>
              </li>
              <li>
                <Link to={fiche.data.liens.activite.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                  Voir les sessions
                </Link>
              </li>
              <li>
                <a href="#modele-couts" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                  Modèle de coûts
                </a>
              </li>
            </ul>
          </header>
          <Formulaire key={fiche.data.id} fiche={fiche.data} retour={depuisActivite ? retour : undefined} />
          <ModeleDeCouts modele={fiche.data.modele_couts} lien={fiche.data.liens.modele_couts} />
          <Suppression fiche={fiche.data} />
        </>
      )}
    </div>
  );
}

function Bloc({ titre, indice, children }: { titre: string; indice?: string; children: ReactNode }) {
  const idTitre = useId();
  return (
    <section aria-labelledby={idTitre} className="flex flex-col gap-3 border-t border-loam-900/10 pt-5">
      <div>
        <h2 id={idTitre} className="m-0 text-lg font-black text-loam-900">
          {titre}
        </h2>
        {indice && <p className={aide}>{indice}</p>}
      </div>
      {children}
    </section>
  );
}

function Champ({ label, indice, children, id }: { label: ReactNode; indice?: string; children: ReactNode; id: string }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {label}
      </label>
      {children}
      {indice && (
        <p id={`${id}-aide`} className={aide}>
          {indice}
        </p>
      )}
    </div>
  );
}

function Case({ label, indice, coche, onChange, id }: { label: string; indice?: string; coche: boolean; onChange: (v: boolean) => void; id: string }) {
  return (
    <div className="flex flex-col gap-0.5">
      <label htmlFor={id} className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-loam-900">
        <input
          id={id}
          type="checkbox"
          checked={coche}
          onChange={(e) => onChange(e.target.checked)}
          aria-describedby={indice ? `${id}-aide` : undefined}
          className={`h-5 w-5 flex-none accent-brand-600 ${focus}`}
        />
        {label}
      </label>
      {indice && (
        <p id={`${id}-aide`} className={`${aide} pl-8`}>
          {indice}
        </p>
      )}
    </div>
  );
}

// Le formulaire du gabarit, partagé avec « Ajouter un type d'activité »
// (`TypeNouveau`) : sans `id`, il crée le type (POST), puis `onCree` dit où aller.
export function Formulaire({ fiche, onCree, retour }: { fiche: GabaritType; onCree?: (id: number) => void; retour?: string }) {
  const navigate = useNavigate();
  const creation = fiche.id === undefined;
  const base = fiche.tarifs[0];
  const [nom, setNom] = useState(fiche.nom);
  const [description, setDescription] = useState(fiche.description);
  const notes = useRef(fiche.notes_source_html ?? fiche.notes);
  const [siteWeb, setSiteWeb] = useState(fiche.site_web);
  const [question, setQuestion] = useState(fiche.question.texte);
  const [obligatoire, setObligatoire] = useState(fiche.question.obligatoire);
  const [experience, setExperience] = useState(fiche.experience);
  const [couleur, setCouleur] = useState(fiche.couleur);
  const [prixBase, setPrixBase] = useState({
    libelle: base?.libelle || "Participation",
    prix: versSaisieCourte(base?.prix_cents),
    acompte: versSaisieCourte(base?.acompte_cents),
    places: String(base?.places ?? ""),
  });
  const [autres, setAutres] = useState<LigneTarif[]>(() =>
    fiche.tarifs.slice(1).map((t) => ({
      cle: nouvelleCle(),
      libelle: t.libelle,
      prix: versSaisieCourte(t.prix_cents),
      acompte: versSaisieCourte(t.acompte_cents),
      places: String(t.places ?? ""),
    })),
  );
  const [packs, setPacks] = useState<LignePack[]>(() =>
    fiche.packs.map((p) => ({ cle: nouvelleCle(), nom: p.nom, prix: versSaisieCourte(p.prix_cents), acompte: versSaisieCourte(p.acompte_cents) })),
  );
  const [formateurs, setFormateurs] = useState<number[]>(fiche.formateurs);
  const [filtre, setFiltre] = useState("");
  // Les formateur·rices gardé·es visibles sous un filtre : celles et ceux
  // choisi·es au moment où le filtre a changé. Décocher quelqu'un qui ne
  // correspond pas au filtre ne fait pas disparaître sa case sous le focus
  // (qui tomberait sur le body) ; elle s'en va au prochain changement du filtre.
  const [gardes, setGardes] = useState<number[]>(fiche.formateurs);
  const [emails, setEmails] = useState<Record<string, boolean>>(() => Object.fromEntries(fiche.emails.map((e) => [e.cle, e.actif])));
  const editables = useMemo(() => fiche.notes_editable ?? corpsGardable(fiche.notes), [fiche.notes_editable, fiche.notes]);
  const [erreurNom, setErreurNom] = useState(false);
  const refNom = useRef<HTMLInputElement>(null);
  const [retrait, setRetrait] = useState("");
  const [annonce, setAnnonce] = useState("");
  const [erreurs, setErreurs] = useState<string[]>([]);
  const modifier = useModifierType(fiche.id ?? 0);
  const creer = useCreerType();
  const enCours = creation ? creer.isPending : modifier.isPending;
  const refAutres = useRef<HTMLDivElement>(null);
  const refPacks = useRef<HTMLDivElement>(null);
  const refAjoutTarif = useRef<HTMLButtonElement>(null);
  const refAjoutPack = useRef<HTMLButtonElement>(null);

  const proposables = useMemo(() => {
    const q = filtre.trim().toLowerCase();
    return q ? fiche.formateurs_proposables.filter((c) => c.nom.toLowerCase().includes(q) || gardes.includes(c.id)) : fiche.formateurs_proposables;
  }, [filtre, fiche.formateurs_proposables, gardes]);

  const nomCouleur = fiche.couleurs.find((c) => c.hex === couleur)?.nom ?? couleur;

  // Une ligne ajoutée reçoit le focus ; une ligne retirée le rend au bouton d'ajout.
  const focaliserDerniere = (zone: RefObject<HTMLDivElement | null>) =>
    window.requestAnimationFrame(() => zone.current?.querySelector<HTMLInputElement>("li:last-child input")?.focus());

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enCours) return;
    setAnnonce("");
    setErreurs([]);
    if (!nom.trim()) {
      setErreurNom(true);
      refNom.current?.focus();
      return;
    }
    // La ligne de base ne part que si le type en avait une ou si on y a écrit
    // quelque chose : pas de « Participation | | » fantôme.
    const libelleSaisi = prixBase.libelle.trim() !== "" && prixBase.libelle.trim() !== "Participation";
    const avecBase = Boolean(base || libelleSaisi || prixBase.prix.trim() || prixBase.acompte.trim() || prixBase.places.trim());
    const tarifs = avecBase ? [prixBase, ...autres] : autres;
    const surErreur = (erreur: Error) => {
      const messages = erreur instanceof ApiError ? (erreur.details as { error?: { messages?: string[] } }).error?.messages : undefined;
      setErreurs(messages?.length ? messages : ["L'enregistrement n'a pas abouti. Réessaie."]);
    };
    const corps = {
      name: nom,
      description,
      ...(editables ? { notes: notes.current } : {}),
      website_url: siteWeb,
      registration_question: question,
      registration_question_required: obligatoire,
      experience,
      color: couleur,
      default_categories: lignesTarifs(tarifs),
      default_packs: lignesPacks(packs),
      trainer_ids: formateurs,
      email_settings: emails,
    };
    if (creation) {
      creer.mutate(corps, { onSuccess: (r) => onCree?.(r.type.id), onError: surErreur });
    } else {
      modifier.mutate(corps, {
        // Depuis la page de l'activité, l'enregistrement y ramène (v1 : `retour=activite`), annonce à l'appui.
        onSuccess: () => (retour ? navigate(retour, { state: { annonce: "Type d'activité enregistré." } }) : setAnnonce("Type d'activité enregistré.")),
        onError: surErreur,
      });
    }
  };

  const cellules = "grid grid-cols-1 gap-2 sm:grid-cols-[minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1fr)_auto] sm:items-end";

  return (
    <form onSubmit={envoyer} noValidate className={`${carte} flex max-w-3xl flex-col gap-5 p-4 sm:p-6`} aria-label={creation ? "Ajouter un type d'activité" : "Gabarit du type d'activité"}>
      <div className="grid gap-4 sm:grid-cols-2">
        <Champ label="Nom" id="type-nom">
          <input
            ref={refNom}
            id="type-nom"
            required
            aria-required="true"
            aria-invalid={erreurNom || undefined}
            aria-describedby={erreurNom ? "type-nom-erreur" : undefined}
            value={nom}
            onChange={(e) => {
              setNom(e.target.value);
              if (e.target.value.trim()) setErreurNom(false);
            }}
            className={champ}
          />
          {erreurNom && (
            <p id="type-nom-erreur" className="m-0 text-sm font-bold text-brand-700">
              Le nom est obligatoire.
            </p>
          )}
        </Champ>
        <Champ label="Description" id="type-description">
          <input id="type-description" value={description} onChange={(e) => setDescription(e.target.value)} className={champ} />
        </Champ>
      </div>

      <div className="flex flex-col gap-1">
        <span id="type-notes-label" className={etiquette}>
          Notes
        </span>
        {editables ? (
          <div className="rounded-xl border border-loam-900/20 bg-white">
            <EditeurRiche
              id="type-notes"
              label="Notes"
              labelledBy="type-notes-label"
              initial={fiche.notes_source_html ?? fiche.notes}
              televerser={(f) => envoyerFichier(f, { hubId: null })}
              avance
              describedBy="type-notes-aide"
              onChange={(html) => {
                notes.current = html;
              }}
            />
          </div>
        ) : (
          <>
            <div
              aria-labelledby="type-notes-label"
              role="group"
              className="break-words rounded-xl border border-loam-900/10 bg-loam-50/60 px-3 py-2 text-[15px] text-loam-900"
              dangerouslySetInnerHTML={{ __html: assainir(fiche.notes, true) }}
            />
            <p className={aide}>
              Ces notes portent un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
            </p>
            {/* Un type qui existe déjà (la page v1 s'ouvre sur son id) : le formulaire de création n'a pas de notes à garder. */}
            {fiche.id !== undefined && (
              <a href={pageV1DuType(fiche.id)} className={`inline-flex min-h-11 items-center self-start font-bold text-brand-700 underline ${focus}`}>
                Modifier les notes dans l'ancienne version
              </a>
            )}
          </>
        )}
        <p id="type-notes-aide" className={aide}>
          Notes internes de l'équipe, jamais montrées au public.
        </p>
      </div>

      <Champ label="Page web du type d'activité" id="type-site">
        <input id="type-site" type="url" inputMode="url" placeholder="https://www.semisto.org/…" value={siteWeb} onChange={(e) => setSiteWeb(e.target.value)} className={champ} />
      </Champ>

      <div className="flex flex-col gap-2 rounded-xl border border-loam-900/10 bg-loam-50/60 p-4">
        <Champ label="Question libre à l'inscription" id="type-question" indice="Posée sur le formulaire d'inscription de toutes les sessions de ce type. Vide : pas de question.">
          <input
            id="type-question"
            maxLength={250}
            placeholder="Quel est ton profil professionnel, en 2 phrases ?"
            value={question}
            onChange={(e) => setQuestion(e.target.value)}
            aria-describedby="type-question-aide"
            className={champ}
          />
        </Champ>
        <Case id="type-question-obligatoire" label="Réponse obligatoire" coche={obligatoire} onChange={setObligatoire} />
      </div>

      <Case
        id="type-experience"
        label="Semisto Experience : ses dates sont ouvertes aux propositions de formateur·rices"
        indice="Les dates se gèrent dans Academy › Experience."
        coche={experience}
        onChange={setExperience}
      />

      <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
        <legend className={`${etiquette} mb-1 p-0`}>Couleur</legend>
        <div className="flex flex-wrap gap-1">
          {fiche.couleurs.map((c) => (
            <label key={c.hex} className="relative inline-flex h-11 w-11 cursor-pointer items-center justify-center">
              <input
                type="radio"
                name="couleur"
                value={c.hex}
                checked={couleur === c.hex}
                onChange={() => setCouleur(c.hex)}
                aria-label={c.nom}
                className="peer absolute inset-0 m-0 cursor-pointer opacity-0"
              />
              <span
                aria-hidden="true"
                className="block h-7 w-7 rounded-full ring-1 ring-inset ring-black/10 peer-checked:ring-2 peer-checked:ring-loam-900 peer-checked:ring-offset-2 peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-brand-600"
                style={{ background: c.hex }}
              />
            </label>
          ))}
        </div>
        <p className={aide}>Couleur choisie : {nomCouleur}</p>
      </fieldset>

      <Bloc titre="Prix de base" indice="Le prix de base de chaque session de ce type, repris à sa création.">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-[minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)_minmax(0,1fr)]">
          <Champ label="Intitulé sur le formulaire d'inscription" id="base-libelle">
            <input id="base-libelle" value={prixBase.libelle} onChange={(e) => setPrixBase({ ...prixBase, libelle: e.target.value })} className={champ} />
          </Champ>
          <Champ label="Prix (€)" id="base-prix">
            <input id="base-prix" inputMode="decimal" value={prixBase.prix} onChange={(e) => setPrixBase({ ...prixBase, prix: e.target.value })} className={champ} />
          </Champ>
          <Champ label="Acompte (€)" id="base-acompte" indice="Vide : paiement intégral à l'inscription.">
            <input
              id="base-acompte"
              inputMode="decimal"
              value={prixBase.acompte}
              onChange={(e) => setPrixBase({ ...prixBase, acompte: e.target.value })}
              aria-describedby="base-acompte-aide"
              className={champ}
            />
          </Champ>
          <Champ label="Places max." id="base-places" indice="Vide : illimité.">
            <input
              id="base-places"
              inputMode="numeric"
              placeholder="Illimité"
              value={prixBase.places}
              onChange={(e) => setPrixBase({ ...prixBase, places: e.target.value })}
              aria-describedby="base-places-aide"
              className={champ}
            />
          </Champ>
        </div>
      </Bloc>

      <Bloc titre="Autres tarifs" indice="Rarement utile : un tarif réduit, un tarif enfant, une bourse… Le quota limite les places à ce tarif.">
        <div ref={refAutres}>
          {autres.length > 0 && (
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {autres.map((t, i) => {
                const maj = (champs: Partial<LigneTarif>) => setAutres(autres.map((x) => (x.cle === t.cle ? { ...x, ...champs } : x)));
                const n = i + 1;
                return (
                  <li key={t.cle} className={cellules} data-testid="autre-tarif">
                    <Champ label={`Intitulé du tarif ${n}`} id={`tarif-${t.cle}-libelle`}>
                      <input id={`tarif-${t.cle}-libelle`} placeholder="ex. Tarif réduit" value={t.libelle} onChange={(e) => maj({ libelle: e.target.value })} className={champ} />
                    </Champ>
                    <Champ label={<>Prix <span className="sr-only">du tarif {n} </span>(€)</>} id={`tarif-${t.cle}-prix`}>
                      <input id={`tarif-${t.cle}-prix`} inputMode="decimal" value={t.prix} onChange={(e) => maj({ prix: e.target.value })} className={champ} />
                    </Champ>
                    <Champ label={<>Acompte <span className="sr-only">du tarif {n} </span>(€)</>} id={`tarif-${t.cle}-acompte`}>
                      <input id={`tarif-${t.cle}-acompte`} inputMode="decimal" value={t.acompte} onChange={(e) => maj({ acompte: e.target.value })} className={champ} />
                    </Champ>
                    <Champ label={<>Places max. <span className="sr-only">du tarif {n}</span></>} id={`tarif-${t.cle}-places`}>
                      <input id={`tarif-${t.cle}-places`} inputMode="numeric" placeholder="Illimité" value={t.places} onChange={(e) => maj({ places: e.target.value })} className={champ} />
                    </Champ>
                    <button
                      type="button"
                      onClick={() => {
                        setAutres(autres.filter((x) => x.cle !== t.cle));
                        setRetrait("Tarif retiré.");
                        refAjoutTarif.current?.focus();
                      }}
                      aria-label={`Retirer le tarif ${t.libelle.trim() || n}`}
                      className={`${bouton} border border-loam-900/20 text-loam-800`}
                    >
                      Retirer
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
        </div>
        <button
          ref={refAjoutTarif}
          type="button"
          onClick={() => {
            setAutres([...autres, { cle: nouvelleCle(), libelle: "", prix: "", acompte: "", places: "" }]);
            setRetrait("");
            focaliserDerniere(refAutres);
          }}
          className={`${bouton} self-start border border-loam-900/20 text-loam-900`}
        >
          Ajouter un tarif
        </button>
      </Bloc>

      <Bloc titre="Packs" indice="Pour venir à plusieurs à prix réduit (un duo, une famille…), au choix de la personne qui s'inscrit.">
        <div ref={refPacks}>
          {packs.length > 0 && (
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {packs.map((p, i) => {
                const maj = (champs: Partial<LignePack>) => setPacks(packs.map((x) => (x.cle === p.cle ? { ...x, ...champs } : x)));
                const n = i + 1;
                return (
                  <li key={p.cle} className="grid grid-cols-1 gap-2 sm:grid-cols-[minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)_auto] sm:items-end" data-testid="pack">
                    <Champ label={`Nom du pack ${n}`} id={`pack-${p.cle}-nom`}>
                      <input id={`pack-${p.cle}-nom`} placeholder="ex. Duo" value={p.nom} onChange={(e) => maj({ nom: e.target.value })} className={champ} />
                    </Champ>
                    <Champ label={<>Prix <span className="sr-only">du pack {n} </span>(€)</>} id={`pack-${p.cle}-prix`}>
                      <input id={`pack-${p.cle}-prix`} inputMode="decimal" value={p.prix} onChange={(e) => maj({ prix: e.target.value })} className={champ} />
                    </Champ>
                    <Champ label={<>Acompte <span className="sr-only">du pack {n} </span>(€)</>} id={`pack-${p.cle}-acompte`}>
                      <input id={`pack-${p.cle}-acompte`} inputMode="decimal" value={p.acompte} onChange={(e) => maj({ acompte: e.target.value })} className={champ} />
                    </Champ>
                    <button
                      type="button"
                      onClick={() => {
                        setPacks(packs.filter((x) => x.cle !== p.cle));
                        setRetrait("Pack retiré.");
                        refAjoutPack.current?.focus();
                      }}
                      aria-label={`Retirer le pack ${p.nom.trim() || n}`}
                      className={`${bouton} border border-loam-900/20 text-loam-800`}
                    >
                      Retirer
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
        </div>
        <button
          ref={refAjoutPack}
          type="button"
          onClick={() => {
            setPacks([...packs, { cle: nouvelleCle(), nom: "", prix: "", acompte: "" }]);
            setRetrait("");
            focaliserDerniere(refPacks);
          }}
          className={`${bouton} self-start border border-loam-900/20 text-loam-900`}
        >
          Ajouter un pack
        </button>
      </Bloc>

      <p role="status" className="sr-only">
        {retrait}
      </p>

      <Bloc titre="Formateurs par défaut">
        <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
          <legend className="sr-only">Formateurs par défaut</legend>
          <p className={aide} aria-live="polite">
            {formateurs.length === 0 ? "Aucun formateur choisi." : `${formateurs.length} choisi${formateurs.length > 1 ? "s" : ""}.`}
          </p>
          {fiche.formateurs_proposables.length > 8 && (
            <Champ label="Filtrer les formateur·rices" id="type-filtre-formateurs">
              <input
                id="type-filtre-formateurs"
                type="search"
                value={filtre}
                onChange={(e) => {
                  setFiltre(e.target.value);
                  setGardes(formateurs);
                }}
                className={champ}
              />
            </Champ>
          )}
          {fiche.formateurs_proposables.length === 0 ? (
            <p className={aide}>Personne dans l'annuaire Academy pour l'instant.</p>
          ) : (
            <ul className="m-0 grid max-h-72 list-none grid-cols-1 gap-x-4 overflow-y-auto p-0 sm:grid-cols-2">
              {proposables.map((c) => (
                <li key={c.id}>
                  <Case
                    id={`formateur-${c.id}`}
                    label={c.nom}
                    coche={formateurs.includes(c.id)}
                    onChange={(v) => setFormateurs(v ? [...formateurs, c.id] : formateurs.filter((x) => x !== c.id))}
                  />
                </li>
              ))}
            </ul>
          )}
        </fieldset>
      </Bloc>

      <Bloc titre="Emails automatiques" indice="Emails envoyés automatiquement aux participants des activités de ce type.">
        <div className="grid grid-cols-1 gap-x-4 sm:grid-cols-2">
          {fiche.emails.map((m) => (
            <Case key={m.cle} id={`email-${m.cle}`} label={m.libelle} coche={emails[m.cle] ?? true} onChange={(v) => setEmails({ ...emails, [m.cle]: v })} />
          ))}
        </div>
      </Bloc>

      {erreurs.length > 0 && (
        <div role="alert" className="rounded-xl border border-brand-600/30 bg-brand-50 p-3 text-brand-800">
          <p className="m-0 font-bold">Le type d'activité n'est pas enregistré.</p>
          <ul className="mb-0 mt-1 pl-5">
            {erreurs.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-3 border-t border-loam-900/10 pt-4">
        <button type="submit" aria-disabled={enCours || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {enCours ? "Enregistrement…" : creation ? "Créer le type d'activité" : "Enregistrer"}
        </button>
        <Link to={retour ?? "/academy/types"} className={`inline-flex min-h-11 items-center text-[15px] text-loam-700 underline ${focus}`}>
          Annuler
        </Link>
        <p role="status" className="m-0 text-sm font-bold text-loam-800">
          {annonce}
        </p>
      </div>
    </form>
  );
}

function ModeleDeCouts({ modele, lien }: { modele: ModeleCouts; lien: string }) {
  const lignes: [string, string | null][] = [
    ["Participant·es visé·es", modele.participants === null ? null : String(modele.participants)],
    ["Coût total", euros(modele.cout_total_cents)],
    ["Coût de revient d'une place", euros(modele.cout_par_place_cents)],
    ["Prix conseillé", modele.prix_conseille_cents === null ? null : `${euros(modele.prix_conseille_cents)} TVAC`],
    ["Prix pratiqué", modele.prix_pratique_cents === null ? null : `${euros(modele.prix_pratique_cents)} TVAC`],
    [
      "Seuil de rentabilité",
      modele.seuil_participants === null
        ? null
        : modele.seuil_participants === 0
          ? "dès la première inscription"
          : `${modele.seuil_participants} inscrit·e${modele.seuil_participants > 1 ? "s" : ""}`,
    ],
  ];
  const remplies = lignes.filter((l): l is [string, string] => l[1] !== null);
  return (
    <section id="modele-couts" aria-labelledby="modele-couts-titre" tabIndex={-1} className={`${carte} flex max-w-3xl flex-col gap-3 p-4 sm:p-6`}>
      <h2 id="modele-couts-titre" className="m-0 text-lg font-black text-loam-900">
        Modèle de coûts
      </h2>
      <p className={aide}>Les coûts habituels d'une session de ce type. Chaque nouvelle session part de ce modèle dans son calcul du prix, puis s'ajuste.</p>
      {modele.renseigne && remplies.length > 0 ? (
        <dl className="m-0 grid grid-cols-1 gap-x-6 gap-y-1 sm:grid-cols-[auto_1fr]">
          {remplies.map(([terme, valeur]) => (
            <div key={terme} className="contents">
              <dt className="text-sm text-loam-600">{terme}</dt>
              <dd className="m-0 mb-1 font-bold tabular-nums text-loam-900 sm:mb-0">{valeur}</dd>
            </div>
          ))}
        </dl>
      ) : (
        <p className="m-0 text-loam-700">Aucun modèle de coûts pour ce type.</p>
      )}
      <Lien url={lien} className={`${bouton} self-start border border-loam-900/20 text-loam-900`}>
        Régler le modèle de coûts
      </Lien>
    </section>
  );
}

function Suppression({ fiche }: { fiche: FicheType }) {
  const [ouvert, setOuvert] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const supprimer = useSupprimerType(fiche.id);
  const navigate = useNavigate();
  const declencheur = useRef<HTMLButtonElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const n = fiche.sessions_rattachees;
  const impact =
    n === 0
      ? "Aucune session ne porte ce type : la suppression est sans conséquence. Le gabarit ne pourra pas être récupéré."
      : `${n} session${n > 1 ? "s portent" : " porte"} ce type : ${n > 1 ? "elles perdront leur" : "elle perdra son"} type et ${
          n > 1 ? "leur" : "sa"
        } couleur de repérage dans le planning. Le gabarit ne pourra pas être récupéré.`;

  const confirmer = () => {
    if (supprimer.isPending) return;
    setErreur(null);
    supprimer.mutate(undefined, {
      onSuccess: () => navigate("/academy/types", { state: { annonce: `« ${fiche.nom} » est supprimé.` } }),
      onError: (e) =>
        setErreur(
          e instanceof ApiError && e.code === "training_type_has_experience_slots"
            ? "Ce type porte des dates Semisto Experience : supprime-les d'abord."
            : "La suppression n'a pas abouti. Réessaie.",
        ),
    });
  };

  return (
    <div className="flex max-w-3xl flex-col items-end gap-3 border-t border-loam-900/10 pt-4">
      {!ouvert ? (
        <button
          ref={declencheur}
          type="button"
          onClick={() => {
            setOuvert(true);
            window.requestAnimationFrame(() => titre.current?.focus());
          }}
          className={`${bouton} border border-brand-600/40 text-brand-700`}
        >
          Supprimer
        </button>
      ) : (
        <section aria-labelledby="supprimer-titre" className="w-full rounded-xl border border-brand-600/30 bg-brand-50 p-4">
          <h2 id="supprimer-titre" ref={titre} tabIndex={-1} className="m-0 break-words text-lg font-black text-brand-800 focus:outline-none">
            Supprimer « {fiche.nom} » ?
          </h2>
          <p className="mb-3 mt-1 text-loam-800">{impact}</p>
          {erreur && (
            <p role="alert" className="mb-3 mt-0 font-bold text-brand-800">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={confirmer} aria-disabled={supprimer.isPending || undefined} className={`${bouton} bg-brand-700 text-white aria-disabled:opacity-60`}>
              {supprimer.isPending ? "Suppression…" : "Supprimer le type"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOuvert(false);
                setErreur(null);
                window.requestAnimationFrame(() => declencheur.current?.focus());
              }}
              className={`${bouton} border border-loam-900/20 text-loam-900`}
            >
              Annuler
            </button>
          </div>
        </section>
      )}
    </div>
  );
}
