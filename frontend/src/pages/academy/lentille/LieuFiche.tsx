import { useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { useFicheLieu, useModifierLieu, useSupprimerLieu, type FicheLieu } from "../../../api/academyLentille";
import { ApiError } from "../../../api/client";
import { bouton, carte, ChromeLentille, focus, Maillon } from "./Chrome";

// Academy › Réglages › Lieux › un lieu, d'après l'écran v1
// `/academio/locations/:id/edit` (« Fiche du lieu ») : le nom, le type de lieu,
// l'adresse, la capacité, le pays, l'hébergement, les coordonnées, le site web,
// les types d'activité adaptés, les notes et la galerie. Tout s'enregistre d'un
// bouton (PATCH /academio/locations/:id) et, comme en v1, ramène à la liste.
// Supprimer annonce son prix (les sessions qui perdent leur lieu) et ramène
// aussi à la liste.

const LISTE = "/academy/reglages/lieux";
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 aria-[invalid=true]:border-red-600 ${focus}`;
const etiquette = "text-sm font-bold text-loam-800";
const aide = "m-0 text-xs text-loam-600";

// Une coordonnée saisie : vide, ou un décimal signé (virgule ou point) dans
// ses bornes. Rend la valeur à envoyer (avec un point), ou null si elle ne va pas.
export function coordonnee(saisie: string, borne: number): string | null {
  const v = saisie.trim().replace(",", ".");
  if (v === "") return "";
  if (!/^[+-]?\d+(\.\d+)?$/.test(v)) return null;
  return Math.abs(Number(v)) <= borne ? v : null;
}

export function LieuFiche() {
  const id = Number(useParams().id);
  // Le nom du fil d'Ariane : la même requête que l'écran, lue dans le cache
  // sans en lancer une seconde (et sans rien demander hors de la lentille).
  const nom = useFicheLieu(id, false).data?.lieu.nom;

  return (
    <ChromeLentille<FicheLieu>
      onglet="settings"
      sousOnglet="locations"
      rubrique={
        <>
          <Maillon>Réglages</Maillon>
          <Maillon url={`/app${LISTE}`}>Lieux</Maillon>
          <Maillon courant>{nom ?? "Fiche du lieu"}</Maillon>
        </>
      }
      // eslint-disable-next-line react-hooks/rules-of-hooks
      requete={(active) => useFicheLieu(id, active)}
      charger="Chargement du lieu…"
      echec="Impossible de charger le lieu."
      introuvable="Ce lieu n'est pas parmi les lieux de formation de ce hub."
    >
      {(d) => (
        <>
          <div className="flex flex-col gap-1">
            <p className="m-0 flex items-center gap-2 text-xs font-bold uppercase tracking-[0.13em] text-loam-600">
              <span aria-hidden="true" className="inline-block h-2.5 w-2.5 rounded-full bg-humus-400" />
              Fiche du lieu
            </p>
            <h2 className="m-0 break-words text-[clamp(1.6rem,4vw,2.2rem)] font-black leading-tight text-loam-900">
              {d.lieu.nom}
            </h2>
          </div>
          <Formulaire key={d.lieu.id} d={d} />
          <Suppression d={d} />
        </>
      )}
    </ChromeLentille>
  );
}

function Champ({ id, libelle, indice, erreur, children }: { id: string; libelle: string; indice?: string; erreur?: string; children: ReactNode }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {libelle}
      </label>
      {children}
      {indice && (
        <p id={`${id}-aide`} className={aide}>
          {indice}
        </p>
      )}
      {erreur && (
        <p id={`${id}-erreur`} className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}

function Formulaire({ d }: { d: FicheLieu }) {
  const l = d.lieu;
  const [nom, setNom] = useState(l.nom);
  const [type, setType] = useState(l.type);
  const [adresse, setAdresse] = useState(l.adresse);
  const [capacite, setCapacite] = useState(l.capacite === null ? "" : String(l.capacite));
  const [pays, setPays] = useState(l.pays);
  const [hebergement, setHebergement] = useState(l.hebergement);
  const [latitude, setLatitude] = useState(l.latitude ?? "");
  const [longitude, setLongitude] = useState(l.longitude ?? "");
  const [site, setSite] = useState(l.site_web);
  const [types, setTypes] = useState<number[]>(l.types_compatibles);
  const [description, setDescription] = useState(l.description);
  const [galerie, setGalerie] = useState(l.galerie.join("\n"));
  const [erreurNom, setErreurNom] = useState<string | null>(null);
  const [erreurCapacite, setErreurCapacite] = useState<string | null>(null);
  const [erreurLatitude, setErreurLatitude] = useState<string | null>(null);
  const [erreurLongitude, setErreurLongitude] = useState<string | null>(null);
  const refLatitude = useRef<HTMLInputElement>(null);
  const refLongitude = useRef<HTMLInputElement>(null);
  const [erreurs, setErreurs] = useState<string[]>([]);
  const refNom = useRef<HTMLInputElement>(null);
  const refCapacite = useRef<HTMLInputElement>(null);
  const refErreurs = useRef<HTMLDivElement>(null);
  const modifier = useModifierLieu(l.id);
  const navigate = useNavigate();
  const idTypes = useId();

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (modifier.isPending) return;
    setErreurs([]);
    const texte = nom.trim();
    const places = capacite.trim();
    const capaciteValide = places === "" || /^\d+$/.test(places);
    const lat = coordonnee(latitude, 90);
    const lon = coordonnee(longitude, 180);
    setErreurNom(texte ? null : "Donne un nom au lieu.");
    setErreurCapacite(capaciteValide ? null : "La capacité est un nombre entier de places, 0 ou plus.");
    setErreurLatitude(lat === null ? "La latitude est un nombre décimal entre -90 et 90, par exemple 50,4669." : null);
    setErreurLongitude(lon === null ? "La longitude est un nombre décimal entre -180 et 180, par exemple 4,8675." : null);
    // Le focus va au premier champ fautif, dans l'ordre de l'écran.
    if (!texte) return refNom.current?.focus();
    if (!capaciteValide) return refCapacite.current?.focus();
    if (lat === null) return refLatitude.current?.focus();
    if (lon === null) return refLongitude.current?.focus();
    modifier.mutate(
      {
        name: texte,
        location_type: type.trim(),
        address: adresse.trim(),
        capacity: places === "" ? null : Number(places),
        country: pays.trim(),
        has_accommodation: hebergement,
        latitude: lat,
        longitude: lon,
        website_url: site.trim(),
        description,
        photo_gallery: galerie,
        compatible_training_type_ids: types,
      },
      {
        // Comme en v1 : la liste des lieux, qui annonce l'enregistrement et
        // rend le focus à la ligne de ce lieu.
        onSuccess: () => navigate(LISTE, { state: { annonce: "Lieu de formation mis à jour.", lieu: l.id } }),
        onError: (err) => {
          const messages = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          setErreurs(messages?.length ? messages : ["L'enregistrement n'a pas abouti. Ce que tu as saisi est gardé, réessaie."]);
          window.requestAnimationFrame(() => refErreurs.current?.focus());
        },
      },
    );
  };

  const decrit = (id: string, indice: boolean, erreur: string | null) => [indice && `${id}-aide`, erreur && `${id}-erreur`].filter(Boolean).join(" ") || undefined;

  return (
    <form onSubmit={envoyer} noValidate aria-label="Fiche du lieu" className={`${carte} flex max-w-2xl flex-col gap-5 p-4 sm:p-6`}>
      {erreurs.length > 0 && (
        <div ref={refErreurs} tabIndex={-1} role="alert" className={`rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-800 ${focus}`}>
          <p className="m-0 font-bold">Le lieu n'est pas enregistré.</p>
          <ul className="m-0 mt-1 pl-5">
            {erreurs.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="grid gap-4 sm:grid-cols-3">
        <div className="sm:col-span-2">
          <Champ id="lieu-nom" libelle="Nom" erreur={erreurNom ?? undefined}>
            <input
              ref={refNom}
              id="lieu-nom"
              value={nom}
              onChange={(e) => {
                setNom(e.target.value);
                if (e.target.value.trim()) setErreurNom(null);
              }}
              required
              aria-required="true"
              aria-invalid={erreurNom ? true : undefined}
              aria-describedby={decrit("lieu-nom", false, erreurNom)}
              autoComplete="off"
              className={champ}
            />
          </Champ>
        </div>
        <Champ id="lieu-type" libelle="Type de lieu">
          <input id="lieu-type" value={type} onChange={(e) => setType(e.target.value)} placeholder="ferme, salle, extérieur…" autoComplete="off" className={champ} />
        </Champ>
      </div>

      <Champ id="lieu-adresse" libelle="Adresse">
        <input id="lieu-adresse" value={adresse} onChange={(e) => setAdresse(e.target.value)} autoComplete="street-address" className={champ} />
      </Champ>

      <div className="grid gap-4 sm:grid-cols-3 sm:items-end">
        <Champ id="lieu-capacite" libelle="Capacité" indice="En places. Vide : non renseignée." erreur={erreurCapacite ?? undefined}>
          <input
            ref={refCapacite}
            id="lieu-capacite"
            inputMode="numeric"
            value={capacite}
            onChange={(e) => {
              setCapacite(e.target.value);
              setErreurCapacite(null);
            }}
            aria-invalid={erreurCapacite ? true : undefined}
            aria-describedby={decrit("lieu-capacite", true, erreurCapacite)}
            className={champ}
          />
        </Champ>
        <Champ id="lieu-pays" libelle="Pays">
          <input id="lieu-pays" value={pays} onChange={(e) => setPays(e.target.value)} autoComplete="country-name" className={champ} />
        </Champ>
        <label htmlFor="lieu-hebergement" className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-loam-900">
          <input id="lieu-hebergement" type="checkbox" checked={hebergement} onChange={(e) => setHebergement(e.target.checked)} className={`h-5 w-5 flex-none ${focus}`} />
          Hébergement sur place
        </label>
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        <Champ id="lieu-latitude" libelle="Latitude" erreur={erreurLatitude ?? undefined}>
          <input
            ref={refLatitude}
            id="lieu-latitude"
            inputMode="decimal"
            value={latitude}
            onChange={(e) => {
              setLatitude(e.target.value);
              setErreurLatitude(null);
            }}
            placeholder="50,4669"
            aria-invalid={erreurLatitude ? true : undefined}
            aria-describedby={decrit("lieu-latitude", false, erreurLatitude)}
            className={champ}
          />
        </Champ>
        <Champ id="lieu-longitude" libelle="Longitude" erreur={erreurLongitude ?? undefined}>
          <input
            ref={refLongitude}
            id="lieu-longitude"
            inputMode="decimal"
            value={longitude}
            onChange={(e) => {
              setLongitude(e.target.value);
              setErreurLongitude(null);
            }}
            placeholder="4,8675"
            aria-invalid={erreurLongitude ? true : undefined}
            aria-describedby={decrit("lieu-longitude", false, erreurLongitude)}
            className={champ}
          />
        </Champ>
      </div>

      <Champ id="lieu-site" libelle="Site web">
        <input id="lieu-site" type="url" inputMode="url" value={site} onChange={(e) => setSite(e.target.value)} placeholder="https://…" className={champ} />
      </Champ>

      <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby={`${idTypes}-compte`}>
        <legend className={`${etiquette} mb-1 p-0`}>Types d'activité adaptés</legend>
        <p id={`${idTypes}-compte`} className={aide} aria-live="polite">
          {types.length === 0 ? "Aucun type choisi." : types.length === 1 ? "1 type choisi." : `${types.length} types choisis.`}
        </p>
        {d.types.length === 0 ? (
          <p className="m-0 text-sm text-loam-600">Aucun type d'activité dans le hub pour l'instant.</p>
        ) : (
          <ul className="m-0 grid max-h-72 list-none grid-cols-1 gap-x-4 overflow-y-auto p-0 sm:grid-cols-2">
            {d.types.map((t) => (
              <li key={t.id}>
                <label htmlFor={`lieu-type-${t.id}`} className="flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-loam-900">
                  <input
                    id={`lieu-type-${t.id}`}
                    type="checkbox"
                    checked={types.includes(t.id)}
                    onChange={(e) => setTypes(e.target.checked ? [...types, t.id] : types.filter((x) => x !== t.id))}
                    className={`h-5 w-5 flex-none ${focus}`}
                  />
                  <span aria-hidden="true" className="inline-block h-2.5 w-2.5 flex-none rounded-full" style={{ background: t.couleur }} />
                  <span className="min-w-0 [overflow-wrap:anywhere]">{t.nom}</span>
                </label>
              </li>
            ))}
          </ul>
        )}
      </fieldset>

      <div className="grid gap-4 sm:grid-cols-2">
        <Champ id="lieu-description" libelle="Notes">
          <textarea id="lieu-description" rows={3} value={description} onChange={(e) => setDescription(e.target.value)} className={`${champ} py-2`} />
        </Champ>
        <Champ id="lieu-galerie" libelle="Galerie (URLs)" indice="Une URL par ligne.">
          <textarea
            id="lieu-galerie"
            rows={3}
            value={galerie}
            onChange={(e) => setGalerie(e.target.value)}
            aria-describedby="lieu-galerie-aide"
            className={`${champ} py-2 font-mono text-xs`}
          />
        </Champ>
      </div>

      <div className="flex flex-wrap items-center gap-3 border-t border-loam-900/10 pt-4">
        <button type="submit" aria-disabled={modifier.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {modifier.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={LISTE} className={`inline-flex min-h-11 items-center text-[15px] text-loam-700 underline ${focus}`}>
          Annuler
        </Link>
        <p role="status" className="sr-only">
          {modifier.isPending ? "Enregistrement du lieu…" : ""}
        </p>
      </div>
    </form>
  );
}

function Suppression({ d }: { d: FicheLieu }) {
  const [ouvert, setOuvert] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const supprimer = useSupprimerLieu(d.lieu.id);
  const navigate = useNavigate();
  const n = d.sessions_rattachees;
  // Le prix de la suppression, comme la confirmation v1 (`confirm_impact`).
  const impact =
    n === 0
      ? "Aucune activité ne s'y tient : la suppression est sans conséquence. Le lieu ne pourra pas être récupéré."
      : `${n === 1 ? "1 activité s'y tient et perdra son lieu." : `${n} activités s'y tiennent et perdront leur lieu.`} Le lieu ne pourra pas être récupéré.`;

  const confirmer = () => {
    if (supprimer.isPending) return;
    setErreur(null);
    supprimer.mutate(undefined, {
      onSuccess: () => navigate(LISTE, { state: { annonce: "Lieu de formation supprimé." } }),
      onError: () => setErreur("La suppression n'a pas abouti. Réessaie."),
    });
  };

  return (
    <div className="flex max-w-2xl flex-col items-end gap-3 border-t border-loam-900/10 pt-4">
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
        <section aria-labelledby="supprimer-lieu-titre" className="w-full rounded-xl border border-brand-600/30 bg-brand-50 p-4">
          <h2 id="supprimer-lieu-titre" ref={titre} tabIndex={-1} className="m-0 break-words text-lg font-black text-brand-800 focus:outline-none">
            Supprimer « {d.lieu.nom} » ?
          </h2>
          <p className="mb-3 mt-1 text-loam-800">{impact}</p>
          {erreur && (
            <p role="alert" className="mb-3 mt-0 font-bold text-brand-800">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={confirmer} aria-disabled={supprimer.isPending || undefined} className={`${bouton} bg-brand-700 text-white aria-disabled:opacity-60`}>
              {supprimer.isPending ? "Suppression…" : "Supprimer le lieu"}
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
