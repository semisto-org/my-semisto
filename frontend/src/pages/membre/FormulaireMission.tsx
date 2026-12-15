import { useId, useMemo, useRef, useState, type ChangeEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier } from "../../api/envoiDirect";
import {
  useEnregistrerMission,
  useFormulaireMission,
  type CorpsMission,
  type FormulaireMission as Formulaire,
} from "../../api/missionCoordination";
import { refusCarnet } from "../../api/notebooks";
import { useAlertText } from "../../lib/announce";
import { echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { champ, erreurDeChamp, piluleClaire, pilulePleine, useFocusApresRendu } from "./carnetsCommun";
import { Echec, refusMembre } from "./Missions";

// Publier ou corriger une mission des Food Forest Heroes (admins du hub), d'après
// la v1 (my_semisto/missions/new et edit, partiel _form) : le hub, le titre, la
// description, le chantier, le statut, la durée et les dates, les places et le
// temps prévu, le lieu, le référent (et le référent par défaut du hub), le
// « premier pas », les résultats, les indicateurs d'impact et les photos
// légendées. Les listes envoyées remplacent les listes : ce qu'on retire ici
// est supprimé, comme en v1.

type Ligne<T> = T & { cle: string };
type Resultat = Ligne<{ id?: number; title: string; achieved: boolean }>;
type Indicateur = Ligne<{ id?: number; name: string; unit: string; target: string; value: string }>;
type Photo = Ligne<{ id?: number; caption: string; url: string | null; signedId?: string; envoi?: "en_cours" | "echec" }>;

let compteur = 0;
const nouvelleCle = () => `ligne-${++compteur}`;

const enChaine = (n: number | null | undefined) => (n === null || n === undefined ? "" : String(n).replace(".", ","));

const pastille =
  "inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full border border-encre/10 px-4 text-sm text-encre-douce has-[:checked]:border-prune has-[:checked]:bg-tuile-lavande has-[:checked]:text-encre has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune";

export function FormulaireMission() {
  const { id = null } = useParams();
  const requete = useFormulaireMission(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? "formulaire" : echecInitial(requete) ? "echec" : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;
  const titre = id ? "Modifier la mission" : "Nouvelle mission";

  return (
    <div className="mx-auto flex min-w-0 max-w-3xl flex-col gap-4 pb-10" data-testid="mission-formulaire">
      <Breadcrumb
        items={
          id
            ? [
                { libelle: "Accueil", to: "/" },
                { libelle: "Missions", to: "/member/missions" },
                { libelle: "Mission", to: `/member/missions/${id}` },
                { libelle: titre },
              ]
            : [{ libelle: "Accueil", to: "/" }, { libelle: "Missions", to: "/member/missions" }, { libelle: titre }]
        }
      />
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.5rem)] font-black leading-tight text-encre focus:outline-none">
          {titre}
        </h1>
        <p className="m-0 text-encre-douce">
          Une mission claire donne envie : un titre parlant, ce qu'on attend, le temps que ça demande, et une ou deux photos.
        </p>
      </header>
      {requete.data ? (
        <Corps key={requete.data.mission.id ?? "new"} f={requete.data} id={id} />
      ) : requete.error instanceof ApiError && requete.error.status === 404 && code !== "no_member" ? (
        <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="mission-formulaire-refus">
          Seuls les admins du hub peuvent publier ou corriger une mission.
        </p>
      ) : echecInitial(requete) ? (
        (refusMembre(code) ?? <Echec quoi="le formulaire" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />)
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      )}
    </div>
  );
}

function Corps({ f, id }: { f: Formulaire; id: string | null }) {
  const m = f.mission;
  const uid = useId();
  const naviguer = useNavigate();
  const enregistrer = useEnregistrerMission(id);
  const [alerte, setAlerte, cleAlerte] = useAlertText();
  const { lier, focaliser } = useFocusApresRendu<"alerte">();
  const editeur = useRef<EditeurHandle>(null);
  const description = useRef(m.description_html);

  const [hub, setHub] = useState(m.hub_id);
  const [titre, setTitre] = useState(m.title);
  const [categorie, setCategorie] = useState(m.category ?? "");
  const [statut, setStatut] = useState(m.status);
  const [duree, setDuree] = useState(m.duration_kind);
  const [debut, setDebut] = useState(m.starts_on ?? "");
  const [fin, setFin] = useState(m.ends_on ?? "");
  const [places, setPlaces] = useState(String(m.places));
  const [enveloppe, setEnveloppe] = useState(enChaine(m.hours_envelope));
  const [lieuType, setLieuType] = useState(m.location_kind);
  const [lieu, setLieu] = useState(m.location);
  const [referent, setReferent] = useState<number | null>(m.referent_id);
  // Comme la v1 : cochée d'office quand le référent est déjà le défaut du hub.
  const [cocheDefaut, setReferentParDefaut] = useState<boolean | null>(null);
  const [premierPas, setPremierPas] = useState(m.first_step);
  const [resultats, setResultats] = useState<Resultat[]>(() =>
    m.outcomes.length > 0 ? m.outcomes.map((o) => ({ ...o, cle: nouvelleCle() })) : [{ cle: nouvelleCle(), title: "", achieved: false }],
  );
  const [indicateurs, setIndicateurs] = useState<Indicateur[]>(() =>
    m.indicators.map((i) => ({ cle: nouvelleCle(), id: i.id, name: i.name, unit: i.unit, target: enChaine(i.target), value: enChaine(i.value) })),
  );
  const [photos, setPhotos] = useState<Photo[]>(() => m.photos.map((p) => ({ cle: nouvelleCle(), id: p.id, caption: p.caption, url: p.url })));
  const [erreurs, setErreurs] = useState<Record<string, string>>({});

  const referents = useMemo(
    () => [{ valeur: "", libelle: "Aucun pour l'instant" }, ...f.candidates.filter((c) => c.hub_id === hub).map((c) => ({ valeur: String(c.id), libelle: c.name }))],
    [f.candidates, hub],
  );
  const hubs = useMemo(() => f.hubs.map((h) => ({ valeur: String(h.id), libelle: h.name })), [f.hubs]);
  const parDefaut = f.default_referents[String(hub)];
  const referentParDefaut = cocheDefaut ?? (referent !== null && referent === parDefaut?.id);

  const champErreur = (nom: string) => erreurs[nom];
  const decrit = (nom: string, aide?: boolean) => [aide ? `${uid}-${nom}-aide` : null, champErreur(nom) ? `${uid}-${nom}-erreur` : null].filter(Boolean).join(" ") || undefined;
  const erreur = (nom: string) =>
    champErreur(nom) ? (
      <p id={`${uid}-${nom}-erreur`} className={erreurDeChamp}>
        {champErreur(nom)}
      </p>
    ) : null;

  const changerHub = (valeur: string) => {
    const neuf = Number(valeur);
    setHub(neuf);
    // Le référent choisi doit être de ce hub ; sinon, le référent par défaut du hub.
    if (referent && !f.candidates.some((c) => c.id === referent && c.hub_id === neuf)) setReferent(f.default_referents[valeur]?.id ?? null);
    else if (!referent && !id) setReferent(f.default_referents[valeur]?.id ?? null);
  };

  const photoChoisie = async (cle: string, e: ChangeEvent<HTMLInputElement>) => {
    const fichier = e.target.files?.[0];
    if (!fichier) return;
    setPhotos((l) => l.map((p) => (p.cle === cle ? { ...p, url: URL.createObjectURL(fichier), envoi: "en_cours" } : p)));
    try {
      const signedId = await envoyerFichier(fichier, { hubId: hub, usage: "mission_photo" });
      setPhotos((l) => l.map((p) => (p.cle === cle ? { ...p, signedId, envoi: undefined } : p)));
    } catch {
      setPhotos((l) => l.map((p) => (p.cle === cle ? { ...p, signedId: undefined, envoi: "echec" } : p)));
    }
  };

  const soumettre = async () => {
    if (enregistrer.isPending) return;
    setAlerte(null);
    if (!titre.trim()) {
      setErreurs({ title: "Indique le titre de la mission." });
      document.getElementById(`${uid}-title`)?.focus();
      return;
    }
    if (photos.some((p) => p.envoi === "en_cours")) {
      setAlerte("Une photo est encore en cours d'envoi. Patiente un instant, puis enregistre.");
      focaliser("alerte");
      return;
    }
    if (photos.some((p) => p.envoi === "echec")) {
      setAlerte("Une photo n'est pas partie. Retire-la ou choisis-la de nouveau.");
      focaliser("alerte");
      return;
    }
    setErreurs({});
    const corps: CorpsMission = {
      mission: {
        ...(id ? {} : { hub_id: hub }),
        title: titre,
        description_html: description.current,
        status: statut,
        category: categorie || null,
        duration_kind: duree,
        starts_on: debut || null,
        ends_on: fin || null,
        places,
        hours_envelope: enveloppe.trim() ? enveloppe.trim().replace(",", ".") : null,
        location_kind: lieuType,
        location: lieu,
        first_step: premierPas,
        referent_id: referent,
        outcomes: resultats.map(({ id: rid, title, achieved }) => ({ id: rid, title, achieved })),
        indicators: indicateurs.map((i) => ({
          id: i.id,
          name: i.name,
          unit: i.unit,
          target: i.target.trim() ? i.target.trim().replace(",", ".") : null,
          value: i.value.trim() ? i.value.trim().replace(",", ".") : "0",
        })),
        photos: photos.filter((p) => p.id || p.signedId).map((p) => ({ id: p.id, caption: p.caption, image: p.signedId })),
      },
      default_referent: referentParDefaut,
    };
    try {
      const r = await enregistrer.mutateAsync(corps);
      naviguer(`/member/missions/${r.mission.id}`, { state: { message: r.notice } });
    } catch (e) {
      const refus = refusCarnet(e, "La mission n'a pas pu être enregistrée. Réessaie.");
      const propres: Record<string, string> = {};
      for (const [cle, message] of Object.entries(refus.champs)) if (cle in CHAMPS) propres[cle] = message;
      setErreurs(propres);
      const premier = Object.keys(CHAMPS).find((c) => propres[c]);
      if (premier === "description") editeur.current?.focus();
      else if (premier) document.getElementById(`${uid}-${CHAMPS[premier]}`)?.focus();
      // Le message complet reste dit, même quand un champ le porte déjà : une
      // erreur sur un résultat ou une photo n'a pas de champ unique.
      setAlerte(refus.message);
      if (!premier) focaliser("alerte");
    }
  };

  return (
    <form
      noValidate
      className="flex min-w-0 flex-col gap-6 rounded-2xl border border-encre/10 bg-white p-5 md:p-6"
      data-testid="mission-form"
      onSubmit={(e) => {
        e.preventDefault();
        void soumettre();
      }}
    >
      {alerte && (
        <p key={cleAlerte} ref={lier("alerte")} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none" data-testid="mission-errors">
          {alerte}
        </p>
      )}

      {!id && f.hubs.length > 1 && (
        <ListeCherchable
          etiquette="Hub"
          etiquetteVisible="text-sm font-semibold text-encre"
          options={hubs}
          valeur={String(hub)}
          onChoisir={changerHub}
          inputId={`${uid}-hub`}
          testId="mission-hub"
        />
      )}

      <div>
        <label htmlFor={`${uid}-title`} className="mb-1 block text-sm font-semibold text-encre">
          Titre <span aria-hidden="true">*</span>
        </label>
        <input
          id={`${uid}-title`}
          className={champ}
          value={titre}
          maxLength={120}
          required
          placeholder="Ex. Coordonner Semisto Experience aux Jardins d'ici"
          aria-invalid={champErreur("title") ? true : undefined}
          aria-describedby={decrit("title")}
          onChange={(e) => setTitre(e.target.value)}
          data-testid="mission-title-input"
        />
        {erreur("title")}
      </div>

      <div>
        <p id={`${uid}-description-libelle`} className="m-0 mb-1 text-sm font-semibold text-encre">
          Description
        </p>
        <EditeurDocument
          ref={editeur}
          id={`${uid}-description`}
          label="Description"
          labelledBy={`${uid}-description-libelle`}
          describedBy={decrit("description", true)}
          invalid={!!champErreur("description")}
          initial={m.description_html}
          onChange={(html) => {
            description.current = html;
          }}
        />
        <p id={`${uid}-description-aide`} className="m-0 mt-1 text-xs text-texte-discret">
          Le contexte, ce que fera la personne, avec qui, ce qu'elle y gagnera.
        </p>
        {erreur("description")}
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        <div>
          <label htmlFor={`${uid}-category`} className="mb-1 block text-sm font-semibold text-encre">
            Chantier
          </label>
          <select id={`${uid}-category`} className={champ} value={categorie} aria-invalid={champErreur("category") ? true : undefined} aria-describedby={decrit("category")} onChange={(e) => setCategorie(e.target.value)} data-testid="mission-category-input">
            <option value="">Choisir un chantier</option>
            {f.categories.map((c) => (
              <option key={c.key} value={c.key}>
                {c.label}
              </option>
            ))}
          </select>
          {erreur("category")}
        </div>
        <div>
          <label htmlFor={`${uid}-status`} className="mb-1 block text-sm font-semibold text-encre">
            Statut
          </label>
          <select id={`${uid}-status`} className={champ} value={statut} aria-invalid={champErreur("status") ? true : undefined} aria-describedby={decrit("status")} onChange={(e) => setStatut(e.target.value)} data-testid="mission-status-input">
            {f.statuses.map((s) => (
              <option key={s.key} value={s.key}>
                {s.label}
              </option>
            ))}
          </select>
          {erreur("status")}
        </div>
      </div>

      <fieldset className="m-0 min-w-0 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-semibold text-encre">Durée</legend>
        <div className="flex flex-wrap gap-2" data-testid="mission-duration-kind">
          {f.duration_kinds.map((k) => (
            <label key={k.key} className={pastille}>
              <input type="radio" name={`${uid}-duree`} className="sr-only" checked={duree === k.key} onChange={() => setDuree(k.key)} />
              {k.label}
            </label>
          ))}
        </div>
        <div className="mt-3 grid gap-4 sm:grid-cols-2">
          <div>
            <label htmlFor={`${uid}-starts_on`} className="mb-1 block text-sm font-semibold text-encre">
              Début
            </label>
            <input id={`${uid}-starts_on`} type="date" className={champ} value={debut} aria-invalid={champErreur("starts_on") ? true : undefined} aria-describedby={decrit("starts_on")} onChange={(e) => setDebut(e.target.value)} />
            {erreur("starts_on")}
          </div>
          <div>
            <label htmlFor={`${uid}-ends_on`} className="mb-1 block text-sm font-semibold text-encre">
              Fin
            </label>
            <input id={`${uid}-ends_on`} type="date" className={champ} value={fin} aria-invalid={champErreur("ends_on") ? true : undefined} aria-describedby={decrit("ends_on", true)} onChange={(e) => setFin(e.target.value)} />
            <p id={`${uid}-ends_on-aide`} className="m-0 mt-1 text-xs text-texte-discret">
              Facultatif pour un rôle au long cours.
            </p>
            {erreur("ends_on")}
          </div>
        </div>
      </fieldset>

      <div className="grid gap-4 sm:grid-cols-2">
        <div>
          <label htmlFor={`${uid}-places`} className="mb-1 block text-sm font-semibold text-encre">
            Nombre de places
          </label>
          <input id={`${uid}-places`} type="number" min={1} max={f.limits.places} className={champ} value={places} aria-invalid={champErreur("places") ? true : undefined} aria-describedby={decrit("places", true)} onChange={(e) => setPlaces(e.target.value)} data-testid="mission-places-input" />
          <p id={`${uid}-places-aide`} className="m-0 mt-1 text-xs text-texte-discret">
            Combien de personnes peuvent porter la mission ensemble.
          </p>
          {erreur("places")}
        </div>
        <div>
          <label htmlFor={`${uid}-hours_envelope`} className="mb-1 block text-sm font-semibold text-encre">
            Temps prévu (heures)
          </label>
          <input id={`${uid}-hours_envelope`} inputMode="decimal" className={champ} value={enveloppe} aria-invalid={champErreur("hours_envelope") ? true : undefined} aria-describedby={decrit("hours_envelope", true)} onChange={(e) => setEnveloppe(e.target.value)} data-testid="mission-envelope-input" />
          <p id={`${uid}-hours_envelope-aide`} className="m-0 mt-1 text-xs text-texte-discret">
            Par mois pour un rôle, au total pour une mission ponctuelle. Se partage entre les personnes assignées.
          </p>
          {erreur("hours_envelope")}
        </div>
      </div>

      <fieldset className="m-0 min-w-0 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-semibold text-encre">Lieu</legend>
        <div className="flex flex-wrap gap-2">
          {f.location_kinds.map((k) => (
            <label key={k.key} className={pastille}>
              <input type="radio" name={`${uid}-lieu-type`} className="sr-only" checked={lieuType === k.key} onChange={() => setLieuType(k.key)} />
              {k.label}
            </label>
          ))}
        </div>
        <div className="mt-3">
          <label htmlFor={`${uid}-location`} className="mb-1 block text-sm font-semibold text-encre">
            Où ?
          </label>
          <input id={`${uid}-location`} className={champ} value={lieu} maxLength={120} placeholder="Ex. Jardins d'ici, Namur" aria-invalid={champErreur("location") ? true : undefined} aria-describedby={decrit("location")} onChange={(e) => setLieu(e.target.value)} data-testid="mission-location-input" />
          {erreur("location")}
        </div>
      </fieldset>

      <div className="flex flex-col gap-2">
        <ListeCherchable
          etiquette="Référent"
          etiquetteVisible="text-sm font-semibold text-encre"
          options={referents}
          valeur={referent ? String(referent) : ""}
          onChoisir={(v) => setReferent(v ? Number(v) : null)}
          inputId={`${uid}-referent_id`}
          invalid={!!champErreur("referent_id")}
          describedBy={decrit("referent_id", true)}
          testId="mission-referent"
        />
        <p id={`${uid}-referent_id-aide`} className="m-0 text-xs text-texte-discret" data-testid="mission-referent-hint">
          {parDefaut
            ? `La personne qui accompagne les Heroes de cette mission et reçoit les « Ça m'intéresse ». Sans choix, c'est ${parDefaut.name}, le référent par défaut du hub.`
            : "La personne qui accompagne les Heroes de cette mission et reçoit les « Ça m'intéresse »."}
        </p>
        {erreur("referent_id")}
        <label className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
          <input type="checkbox" className="size-5" checked={referentParDefaut} onChange={(e) => setReferentParDefaut(e.target.checked)} data-testid="mission-default-referent-input" />
          Référent par défaut des missions du hub
        </label>
      </div>

      <label className="inline-flex min-h-11 items-start gap-2 text-sm text-encre">
        <input type="checkbox" className="mt-0.5 size-5" checked={premierPas} onChange={(e) => setPremierPas(e.target.checked)} data-testid="mission-first-step-input" />
        <span>
          <span className="block font-semibold">Premier pas</span>
          <span className="block text-xs text-texte-discret">Une mission simple, idéale pour une première expérience. Elle apparaît en tête de liste.</span>
        </span>
      </label>

      <Rangees
        legende="Résultats attendus"
        aide="Un ou plusieurs. Coche-les quand ils sont atteints."
        ajouter="Ajouter un résultat"
        testId="mission-outcomes-fieldset"
        lignes={resultats}
        setLignes={setResultats}
        vide={() => ({ cle: nouvelleCle(), title: "", achieved: false })}
        nom={(l, i) => l.title || `Résultat ${i + 1}`}
      >
        {(l, maj, i) => (
          <>
            <label className="min-w-0 flex-1 basis-56">
              <span className="sr-only">Résultat {i + 1}</span>
              <input className={champ} value={l.title} maxLength={200} placeholder="Ex. 3 visites guidées par mois" onChange={(e) => maj({ title: e.target.value })} data-testid="mission-outcome-title" />
            </label>
            <label className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
              <input type="checkbox" className="size-5" checked={l.achieved} onChange={(e) => maj({ achieved: e.target.checked })} data-testid="mission-outcome-achieved-box" />
              Atteint
            </label>
          </>
        )}
      </Rangees>

      <Rangees
        legende="Indicateurs d'impact (facultatif)"
        aide="Pour une mission qui se compte : arbres plantés, graines récoltées. Une mission de coordination n'en a pas besoin."
        ajouter="Ajouter un indicateur"
        testId="mission-indicators-fieldset"
        lignes={indicateurs}
        setLignes={setIndicateurs}
        vide={() => ({ cle: nouvelleCle(), name: "", unit: "", target: "", value: "" })}
        nom={(l, i) => l.name || `Indicateur ${i + 1}`}
      >
        {(l: Indicateur, maj: (p: Partial<Indicateur>) => void) => (
          <>
            <IndicateurChamp libelle="Indicateur" valeur={l.name} exemple="Ex. Arbres plantés" onChange={(v) => maj({ name: v })} large />
            <IndicateurChamp libelle="Unité" valeur={l.unit} exemple="Ex. arbres" onChange={(v) => maj({ unit: v })} />
            <IndicateurChamp libelle="Cible" valeur={l.target} onChange={(v) => maj({ target: v })} decimal />
            <IndicateurChamp libelle="Atteint" valeur={l.value} onChange={(v) => maj({ value: v })} decimal />
          </>
        )}
      </Rangees>

      <Rangees
        legende="Photos"
        aide={`JPEG, PNG, WebP ou HEIC, 10 Mo maximum chacune. Une légende par photo ; la première sert de couverture. ${f.limits.max_photos} photos au plus.`}
        ajouter="Ajouter une photo"
        testId="mission-photos-fieldset"
        lignes={photos}
        setLignes={setPhotos}
        vide={() => ({ cle: nouvelleCle(), caption: "", url: null })}
        nom={(l, i) => l.caption || `Photo ${i + 1}`}
        maximum={f.limits.max_photos}
      >
        {(l: Photo, maj: (p: Partial<Photo>) => void, i: number) => (
          <>
            {l.url ? (
              <img src={l.url} alt="" className="size-16 flex-none rounded-lg object-cover" />
            ) : (
              <span className="size-16 flex-none rounded-lg bg-tuile-lavande" aria-hidden="true" />
            )}
            {!l.id && (
              <label className={`${piluleClaire} cursor-pointer has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune`}>
                {l.url ? "Changer la photo" : "Choisir une photo"}
                <input type="file" accept="image/jpeg,image/png,image/webp,image/heic,image/heif" className="sr-only" onChange={(e) => void photoChoisie(l.cle, e)} data-testid="mission-photo-file" />
              </label>
            )}
            <label className="min-w-0 flex-1 basis-48">
              <span className="block text-xs text-texte-discret">Légende de la photo {i + 1}</span>
              <input className={champ} value={l.caption} maxLength={200} placeholder="Ex. La grainothèque des Jardins d'ici" onChange={(e) => maj({ caption: e.target.value })} data-testid="mission-photo-caption-input" />
            </label>
            {l.envoi === "en_cours" && (
              <span role="status" className="text-xs text-texte-discret">
                Envoi en cours…
              </span>
            )}
            {l.envoi === "echec" && <span className="text-xs font-semibold text-alerte">Cette photo n'est pas partie.</span>}
          </>
        )}
      </Rangees>

      <div className="flex flex-wrap items-center gap-3 border-t border-encre/7 pt-5">
        <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={pilulePleine} data-testid="mission-submit">
          {enregistrer.isPending ? "Enregistrement…" : id ? "Enregistrer" : "Publier la mission"}
        </button>
        <Link to={id ? `/member/missions/${id}` : "/member/missions"} className={piluleClaire}>
          Annuler
        </Link>
      </div>
    </form>
  );
}

// Les champs que le serveur peut refuser, et l'élément qui reçoit le focus.
const CHAMPS: Record<string, string> = {
  title: "title",
  description: "description",
  category: "category",
  status: "status",
  starts_on: "starts_on",
  ends_on: "ends_on",
  places: "places",
  hours_envelope: "hours_envelope",
  location: "location",
  referent_id: "referent_id",
};

function IndicateurChamp({ libelle, valeur, exemple, onChange, large = false, decimal = false }: { libelle: string; valeur: string; exemple?: string; onChange: (v: string) => void; large?: boolean; decimal?: boolean }) {
  return (
    <label className={`min-w-0 ${large ? "flex-1 basis-48" : "basis-28"}`}>
      <span className="block text-xs text-texte-discret">{libelle}</span>
      <input className={champ} value={valeur} placeholder={exemple} inputMode={decimal ? "decimal" : undefined} onChange={(e) => onChange(e.target.value)} />
    </label>
  );
}

// Une liste de lignes à ajouter, retirer et ordonner (le `mission-rows` de la v1),
// avec des boutons de 44 px et le focus rendu à la ligne voisine après un geste.
function Rangees<T extends { cle: string }>({
  legende,
  aide,
  ajouter,
  testId,
  lignes,
  setLignes,
  vide,
  nom,
  maximum,
  children,
}: {
  legende: string;
  aide: string;
  ajouter: string;
  testId: string;
  lignes: T[];
  setLignes: (f: (l: T[]) => T[]) => void;
  vide: () => T;
  nom: (l: T, i: number) => string;
  maximum?: number;
  children: (l: T, maj: (p: Partial<T>) => void, i: number) => React.ReactNode;
}) {
  const [annonce, setAnnonce] = useState("");
  const conteneur = useRef<HTMLDivElement>(null);
  const bouton = "inline-flex min-h-11 min-w-11 items-center justify-center rounded-full border border-encre/10 px-3 text-sm font-semibold text-encre-douce hover:border-prune hover:text-encre focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-40";
  const ajouterBouton = useRef<HTMLButtonElement>(null);
  // Le focus ne reste jamais sur un bouton démonté : la même flèche de la ligne
  // à sa nouvelle place (elle reste focalisable, `aria-disabled`), la ligne
  // voisine après un retrait, « Ajouter » quand il ne reste plus rien.
  const focaliserLigne = (i: number, geste?: string) =>
    window.setTimeout(() => {
      const ligne = conteneur.current?.querySelectorAll<HTMLElement>("[data-ligne]")[i];
      const cible = (geste ? ligne?.querySelector<HTMLElement>(`[data-geste="${geste}"]`) : null) ?? ligne?.querySelector<HTMLElement>("input, button") ?? ajouterBouton.current;
      cible?.focus();
    }, 0);

  const deplacer = (i: number, pas: number) => {
    const j = i + pas;
    if (j < 0 || j >= lignes.length) return;
    setLignes((l) => {
      const copie = [...l];
      [copie[i], copie[j]] = [copie[j]!, copie[i]!];
      return copie;
    });
    setAnnonce(`${nom(lignes[i]!, i)} : position ${j + 1} sur ${lignes.length}.`);
    focaliserLigne(j, pas < 0 ? "monter" : "descendre");
  };
  const retirer = (i: number) => {
    const retire = nom(lignes[i]!, i);
    setLignes((l) => l.filter((_, k) => k !== i));
    setAnnonce(`${retire} retiré.`);
    focaliserLigne(Math.max(0, i - 1));
  };

  return (
    <fieldset className="m-0 min-w-0 border-0 p-0" data-testid={testId}>
      <legend className="p-0 text-sm font-semibold text-encre">{legende}</legend>
      <p className="m-0 mb-3 mt-1 text-xs text-texte-discret">{aide}</p>
      <div ref={conteneur} className="flex flex-col gap-3">
        {lignes.map((l, i) => (
          <div key={l.cle} data-ligne className="flex flex-wrap items-end gap-2 rounded-xl border border-encre/10 p-2">
            {children(l, (p) => setLignes((tout) => tout.map((x) => (x.cle === l.cle ? { ...x, ...p } : x))), i)}
            <span className="ml-auto inline-flex flex-wrap gap-1">
              <button type="button" className={bouton} data-geste="monter" aria-disabled={i === 0 || undefined} aria-label={`Monter : ${nom(l, i)}`} onClick={() => deplacer(i, -1)}>
                <span aria-hidden="true">↑</span>
              </button>
              <button type="button" className={bouton} data-geste="descendre" aria-disabled={i === lignes.length - 1 || undefined} aria-label={`Descendre : ${nom(l, i)}`} onClick={() => deplacer(i, 1)}>
                <span aria-hidden="true">↓</span>
              </button>
              <button type="button" className={bouton} aria-label={`Retirer : ${nom(l, i)}`} onClick={() => retirer(i)}>
                Retirer
              </button>
            </span>
          </div>
        ))}
      </div>
      <button
        ref={ajouterBouton}
        type="button"
        className={`${piluleClaire} mt-3`}
        disabled={maximum !== undefined && lignes.length >= maximum}
        onClick={() => {
          setLignes((l) => [...l, vide()]);
          focaliserLigne(lignes.length);
        }}
        data-testid={`${testId}-ajouter`}
      >
        + {ajouter}
      </button>
      <span role="status" className="sr-only">
        {annonce}
      </span>
    </fieldset>
  );
}
