import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { SearchInput, SegmentedControl } from "../../ui/Champs";
import { ApiError } from "../../api/client";
import {
  useBrouillons,
  useDossier,
  useFicheProjet,
  useExpansionDossier,
  useFilDAriane,
  useGarderOuverts,
  useRangerCoffre,
  type ArchiveDossier,
  type Brouillon,
  type ContenuDossier,
  type Dossier,
  type ElementCoffre,
  type Maillon,
} from "../../api/documents";
import { useMesProjets } from "../../api/myProjects";
import { avecRetourAcademy, lienBrouillonDocument, lienDuDocument, lienNouveauDocument } from "../../api/projectDocument";
import { lienDuLienCloud, lienNouveauLienCloud } from "../../api/projectCloudLink";
import { lienModifierDossier, lienNouveauDossier } from "../../api/projectFolder";
import { lienDuFichier, lienEnvoyerFichiers } from "../../api/projectUpload";
import { ouvrirRecording } from "../../lib/v1";
import { dateLongue, heure, ilYa } from "../../lib/dates";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { DepotSurLaListe, TYPE_LIGNE } from "./DepotSurLaListe";
import { DocumentsEnTete } from "./DocumentsEnTete";
import { BarreSelection } from "./SelectionCoffre";
import { RangerDansLaBibliotheque } from "./RangerDansLaBibliotheque";

// L'onglet Documents d'un projet : son coffre « Docs & fichiers », d'après
// l'écran v1 (vaults/show). Les dossiers s'ouvrent ici, un par un, comme les
// documents, les fichiers et les liens cloud (leur page, et les quatre entrées
// du menu « + Nouveau »). Un dossier qui n'est pas la racine se renomme et se
// déplace par « Renommer ou déplacer ». Les quatre tris de la v1, « Par type »
// par défaut : l'ordre rendu par le serveur. « Sélectionner » ouvre les gestes
// groupés de la v1 (déplacer, copier, renommer, colorer, archiver, corbeille).
// Le filtre par type (`?type=`) et par extension (`?extension=`), « Garder les
// dossiers ouverts » (avec l'ouverture des dossiers en place) et « Télécharger
// ce dossier » (le zip, fabriqué par la route v1 puis rendu ici) en font partie.
// « Rangés à la main » se range ici : glisser une ligne, ou « Monter » et
// « Descendre » au clavier (v1 `reorder_vault_path`). Des fichiers déposés sur
// la liste partent comme par « Envoyer des fichiers » (`DepotSurLaListe`).

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold no-underline focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";

export type Tri = "type" | "nom" | "recents" | "manuel";
const TRIS: [Tri, string][] = [
  ["type", "Par type"],
  ["nom", "Par nom"],
  ["recents", "Récents"],
  ["manuel", "Rangés à la main"],
];

// Les types du filtre : la valeur de `?type=` et le genre d'élément qu'elle garde.
const TYPES: [string, string, ElementCoffre["recordable_type"] | "Vault" | null][] = [
  ["tout", "Tout", null],
  ["dossiers", "Dossiers", "Vault"],
  ["documents", "Documents", "Document"],
  ["fichiers", "Fichiers", "Upload"],
  ["liens", "Liens cloud", "CloudLink"],
];

export const extensionDe = (nom: string | null | undefined) => (nom ? (/\.([a-z0-9]{1,12})$/i.exec(nom)?.[1]?.toLowerCase() ?? null) : null);

type Ligne = { type: "dossier"; r: Dossier } | { type: "element"; r: ElementCoffre };

const RANG = { Vault: 0, Document: 1, Upload: 2, CloudLink: 3 } as const;

const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

// Comparaisons sans données de locale (l'ICU varie d'une machine à l'autre) :
// le nom sans accents ni casse, puis l'id pour départager.
const parNom = (a: Ligne, b: Ligne) => {
  const x = plat(a.r.title);
  const y = plat(b.r.title);
  return x < y ? -1 : x > y ? 1 : a.r.id - b.r.id;
};
const parRang = (a: Ligne, b: Ligne) => RANG[a.r.recordable_type] - RANG[b.r.recordable_type];

// L'ordre d'affichage, d'après VaultOrdering v1. « Par type » garde l'ordre du
// serveur (dossiers, puis documents, fichiers et liens). « Rangés à la main »
// mêle les quatre types par position, comme la v1.
export function trier(lignes: Ligne[], tri: Tri): Ligne[] {
  const copie = [...lignes];
  if (tri === "type") return copie;
  if (tri === "manuel")
    return copie.sort((a, b) => (a.r.position ?? Number.MAX_SAFE_INTEGER) - (b.r.position ?? Number.MAX_SAFE_INTEGER) || parNom(a, b));
  if (tri === "nom") return copie.sort((a, b) => parRang(a, b) || parNom(a, b));
  return copie.sort((a, b) => parRang(a, b) || (a.r.created_at < b.r.created_at ? 1 : a.r.created_at > b.r.created_at ? -1 : b.r.id - a.r.id));
}

const nombre = new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 1 });
export function taille(octets: number): string {
  if (octets < 1024) return `${octets} octet${octets > 1 ? "s" : ""}`;
  if (octets < 1024 ** 2) return `${nombre.format(octets / 1024)} Ko`;
  if (octets < 1024 ** 3) return `${nombre.format(octets / 1024 ** 2)} Mo`;
  return `${nombre.format(octets / 1024 ** 3)} Go`;
}

// Le type d'un fichier, d'après son extension. Sans extension : « Fichier » seul.
export function genreDeFichier(nom: string | null | undefined): string {
  const ext = nom ? /\.([a-z0-9]{1,8})$/i.exec(nom)?.[1] : undefined;
  return ext ? `Fichier ${ext.toUpperCase()}` : "Fichier";
}

// Seuls http(s) s'ouvrent depuis la liste : une autre URL (javascript:, data:)
// reste lisible sur la page v1 du lien, jamais cliquable ici.
function lienSur(url: string | null): URL | null {
  if (!url) return null;
  try {
    const u = new URL(url);
    return u.protocol === "https:" || u.protocol === "http:" ? u : null;
  } catch {
    return null;
  }
}

const elements = (n: number) => (n === 0 ? "Aucun élément." : `${n} élément${n > 1 ? "s" : ""}.`);

// L'onglet se monte aussi ailleurs (Academy › Documents) : le projet, le chemin
// des dossiers, l'en-tête et un avis propre à un dossier se passent alors en
// props ; sans elles, c'est l'onglet Documents du projet de l'URL.
export type DocumentsProps = {
  projetId?: number;
  base?: string;
  enTete?: ReactNode;
  avis?: (dossierId: number) => ReactNode;
};

export function Documents({ projetId: projetImpose, base, enTete, avis }: DocumentsProps = {}) {
  const { id, dossierId } = useParams();
  const projetId = projetImpose ?? Number(id);
  const demande = dossierId ? Number(dossierId) : null;
  const [params, setParams] = useSearchParams();
  const triDemande = params.get("sort");
  const tri: Tri = TRIS.some(([t]) => t === triDemande) ? (triDemande as Tri) : "type";
  const typeDemande = params.get("type");
  const typeChoisi = TYPES.find(([t]) => t === typeDemande)?.[0] ?? "tout";
  const fichierDemande = params.get("extension");
  const [filtre, setFiltre] = useState("");
  const [aFiltre, setAFiltre] = useState(false);
  const titre = useRef<HTMLHeadingElement>(null);
  const cadre = useRef<HTMLDivElement>(null);
  const titreDossier = useRef<HTMLHeadingElement>(null);
  // La sélection des gestes groupés : null hors du mode « Sélectionner ».
  const [selection, setSelection] = useState<number[] | null>(null);
  // « Ranger dans la Bibliothèque » le dossier ouvert (pas la racine du coffre).
  const [rangerDossier, setRangerDossier] = useState(false);
  const navigate = useNavigate();
  const [retourGeste, setRetourGeste] = useState("");
  const declencheurSelection = useRef<HTMLButtonElement>(null);
  const barreSelection = useRef<HTMLDivElement>(null);

  const projets = useMesProjets("tous");
  const ligne = projets.data?.projets.find((p) => p.id === projetId) ?? null;
  const hubId = ligne?.hub_id ?? null;
  const fiche = useFicheProjet(projetId, hubId);
  const coffres = (fiche.data?.tools ?? []).filter((t) => t.kind === "vault" && t.root_recording_id !== null);
  const racines = coffres.map((t) => t.root_recording_id as number);
  const defaut = coffres.find((t) => t.enabled)?.root_recording_id ?? null;
  const cible = demande ?? defaut;

  const dossier = useDossier(cible, hubId, true);
  const brut: ContenuDossier | null = dossier.data?.vault ?? null;
  const fil = useFilDAriane(brut as Maillon | null, racines, projetId, hubId);
  const outil = fil.data ? (coffres.find((t) => t.root_recording_id === fil.data?.racine) ?? null) : null;
  const courant = fil.data && outil?.enabled ? brut : null;
  const brouillons = useBrouillons(courant ? hubId : null);

  const ecrivable = fiche.data?.writable ?? false;
  const archive = (fiche.data?.status ?? (ligne?.archived ? "archived" : "")) === "archived";
  const lectureSeule = fiche.data ? !ecrivable : !!ligne?.read_only;

  const enChargement =
    projets.isPending || (hubId !== null && fiche.isPending) || (cible !== null && dossier.isPending) || (brut !== null && fil.isPending);

  const changerParam = (cle: string, valeur: string | null) => {
    const suivant = new URLSearchParams(params);
    if (valeur === null) suivant.delete(cle);
    else suivant.set(cle, valeur);
    setParams(suivant, { replace: true });
  };
  const changerTri = (t: Tri) => changerParam("sort", t === "type" ? null : t);

  const viderFiltre = () => {
    setFiltre("");
    setAFiltre(false);
  };

  // Un autre dossier : on repart sans filtre (déjà vidé au clic, ici pour le
  // retour arrière) et le focus va sur son titre une fois affiché. Jamais au
  // premier chargement ; et si rien ne s'affiche, on lâche la cible pour
  // qu'un rechargement plus tard ne vole pas le focus.
  const premier = useRef(true);
  const cibleFocus = useRef<number | null>(null);
  useEffect(() => {
    if (premier.current) {
      premier.current = false;
      return;
    }
    viderFiltre();
    cibleFocus.current = cible;
  }, [demande]);
  const vue = courant?.id ?? null;
  // Un autre dossier repart sans sélection.
  useEffect(() => {
    setSelection(null);
    setRetourGeste("");
  }, [vue]);

  // « Document mis à la corbeille. », « Brouillon enregistré. » : l'écran d'avant
  // laisse sa phrase, dite ici une fois le dossier affiché, focus au titre.
  const [arrivee, setArrivee] = useState("");
  const titreDArrivee = enTete === undefined ? titre : titreDossier;
  useAnnonceDArrivee(Boolean(courant) && !enChargement, titreDArrivee, setArrivee);
  useEffect(() => {
    if (cibleFocus.current === null || enChargement) return;
    if (vue !== null && vue === cibleFocus.current) titreDossier.current?.focus();
    cibleFocus.current = null;
  }, [demande, vue, enChargement]);

  const toutes = useMemo<Ligne[]>(
    () =>
      courant
        ? [...courant.folders.map((r) => ({ type: "dossier" as const, r })), ...courant.items.map((r) => ({ type: "element" as const, r }))]
        : [],
    [courant],
  );
  const motif = filtre.trim();
  // Les extensions réellement présentes dans CE dossier (comme la v1) : une
  // extension demandée qui n'y est pas ne filtre rien.
  const extensions = useMemo(
    () => [...new Set(toutes.flatMap((l) => (l.r.recordable_type === "Upload" ? [extensionDe(l.r.file?.filename)] : [])).filter((e): e is string => !!e))].sort(),
    [toutes],
  );
  const fichier = fichierDemande && extensions.includes(fichierDemande) ? fichierDemande : null;
  const genreGarde = TYPES.find(([t]) => t === typeChoisi)?.[2] ?? null;
  const lignes = useMemo(() => {
    const m = plat(motif);
    return trier(
      toutes.filter(
        (l) =>
          (!m || plat(l.r.title).includes(m)) &&
          (!genreGarde || l.r.recordable_type === genreGarde) &&
          (!fichier || (l.r.recordable_type === "Upload" && extensionDe(l.r.file?.filename) === fichier)),
      ),
      tri,
    );
  }, [toutes, motif, tri, genreGarde, fichier]);
  const filtreActif = motif !== "" || genreGarde !== null || fichier !== null;

  // Les dossiers ouverts en place et « garder ouverts » : lus du serveur, puis
  // tenus ici pour répondre au clic sans attendre l'aller-retour.
  const vueServeur = dossier.data?.view;
  const cleVue = JSON.stringify([courant?.id, vueServeur?.keep_folders_open, vueServeur?.open_folder_ids]);
  const [ouverts, setOuverts] = useState<number[]>([]);
  const [garder, setGarder] = useState(false);
  useEffect(() => {
    setOuverts(vueServeur?.open_folder_ids ?? []);
    setGarder(vueServeur?.keep_folders_open ?? false);
  }, [cleVue]);
  // « Rangés à la main » : l'ordre complet du dossier (filtre ou non), et ce
  // qui se glisse. Le focus revient sur le bouton pressé une fois la ligne déplacée.
  const ranger = useRangerCoffre();
  const glisse = useRef<number | null>(null);
  const focusApres = useRef<string | null>(null);
  useEffect(() => {
    if (focusApres.current === null) return;
    const bouton = cadre.current?.querySelector<HTMLElement>(`[data-rang="${focusApres.current}"]`);
    focusApres.current = null;
    bouton?.focus();
  }, [lignes]);
  const peutRanger = ecrivable && tri === "manuel" && hubId !== null && courant !== null;
  const deplacer = (id: number, cibleId: number, bouton: string | null) => {
    if (!peutRanger || !courant || id === cibleId || ranger.isPending) return;
    const ordre = trier(toutes, "manuel").map((l) => l.r.id);
    const de = ordre.indexOf(id);
    const vers = ordre.indexOf(cibleId);
    if (de < 0 || vers < 0) return;
    ordre.splice(vers, 0, ...ordre.splice(de, 1));
    const titre = toutes.find((l) => l.r.id === id)?.r.title ?? "";
    const position = lignes.map((l) => l.r.id).indexOf(cibleId) + 1;
    if (bouton) focusApres.current = bouton;
    ranger.mutate(
      { vaultId: courant.id, hubId: hubId as number, ids: ordre },
      {
        onSuccess: () => setRetourGeste(`« ${titre} » rangé en position ${position} sur ${lignes.length}.`),
        onError: () => setRetourGeste(`Impossible de ranger « ${titre} ». L'ordre n'a pas changé.`),
      },
    );
  };
  const voisin = (id: number, sens: -1 | 1) => lignes[lignes.findIndex((l) => l.r.id === id) + sens]?.r.id ?? null;
  const rangDe = (id: number): Rang | null =>
    !peutRanger
      ? null
      : {
          monter: () => {
            const v = voisin(id, -1);
            if (v !== null) deplacer(id, v, `${id}-monter`);
          },
          descendre: () => {
            const v = voisin(id, 1);
            if (v !== null) deplacer(id, v, `${id}-descendre`);
          },
          premier: voisin(id, -1) === null,
          dernier: voisin(id, 1) === null,
          glisse: {
            debut: () => {
              glisse.current = id;
            },
            fin: () => {
              glisse.current = null;
            },
            survole: () => glisse.current !== null && glisse.current !== id,
            depose: () => {
              if (glisse.current !== null) deplacer(glisse.current, id, null);
              glisse.current = null;
            },
          },
        };

  const expansion = useExpansionDossier(hubId ?? 0);
  const garderOuverts = useGarderOuverts(hubId ?? 0);
  const basculer = (d: Dossier, ouvrir: boolean) => {
    setOuverts((cur) => (ouvrir ? [...cur, d.id] : cur.filter((x) => x !== d.id)));
    // Replier alors que « garder ouverts » est actif : le serveur fige les autres et éteint le réglage.
    if (!ouvrir && garder) {
      setOuverts(courant!.folders.map((f) => f.id).filter((x) => x !== d.id));
      setGarder(false);
    }
    expansion.mutate(
      { id: d.id, ouvert: ouvrir },
      {
        onError: () => setRetourGeste(`Impossible ${ouvrir ? "d'ouvrir" : "de replier"} « ${d.title} ».`),
        onSuccess: () => setRetourGeste(`« ${d.title} » ${ouvrir ? "ouvert" : "replié"}.`),
      },
    );
  };
  const changerGarder = (v: boolean) => {
    setGarder(v);
    if (v) setOuverts(courant!.folders.map((f) => f.id));
    garderOuverts.mutate(v, {
      onError: () => {
        setGarder(!v);
        setRetourGeste("Impossible de changer ce réglage.");
      },
      onSuccess: () => setRetourGeste(v ? "Les dossiers restent ouverts." : "Les dossiers ne restent plus ouverts."),
    });
  };

  const annonce = !courant
    ? ""
    : filtreActif
      ? lignes.length === 0
        ? motif
          ? `Aucun élément ne correspond à « ${motif} ».`
          : "Aucun élément ne correspond à ce filtre."
        : elements(lignes.length)
      : aFiltre
        ? elements(toutes.length)
        : "";

  const requetes = [projets, fiche, dossier, fil];
  const enEchec = requetes.filter((q) => q.isError);
  const introuvable = (e: unknown) => e instanceof ApiError && (e.status === 404 || e.status === 403);
  // Le focus revient au titre de l'onglet ; monté sans en-tête (Academy ›
  // Documents, `enTete={null}`), il n'y a pas de titre ici : la page elle-même
  // le reçoit, jamais le document entier.
  const reessayer = () => void Promise.all(enEchec.map((q) => q.refetch())).finally(() => (titre.current ?? cadre.current)?.focus());

  const suffixe = params.toString() ? `?${params}` : "";
  const racineDesLiens = base ?? `/projects/${projetId}/documents`;
  const lienDocuments = `${racineDesLiens}${suffixe}`;
  const lienDossier = (d: { id: number }) => (d.id === defaut ? lienDocuments : `${racineDesLiens}/${d.id}${suffixe}`);

  let contenu: ReactNode;
  if (enChargement) {
    contenu = (
      <p role="status" className="m-0 text-texte-discret">
        Chargement des documents…
      </p>
    );
  } else if (enEchec.length > 0 && !enEchec.every((q) => introuvable(q.error))) {
    contenu = (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger les documents.</p>
        <button type="button" onClick={reessayer} className={`${bouton} bg-vert-action px-4 text-white`}>
          Réessayer
        </button>
      </div>
    );
  } else if (!ligne || fiche.isError) {
    contenu = <p className="m-0 text-encre-douce">Ce projet est introuvable, ou tu n'y as pas accès.</p>;
  } else if (coffres.length === 0) {
    contenu = (
      <p className="m-0 text-encre-douce">
        Ce projet n'a pas d'outil Documents.{" "}
        <Link to={`/projects/${projetId}`} className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
          Retour au projet
        </Link>
      </p>
    );
  } else if (cible === null || (outil && !outil.enabled)) {
    contenu = <p className="m-0 text-encre-douce">Cet outil est désactivé.</p>;
  } else if (!courant) {
    contenu = (
      <div className="flex flex-wrap items-center gap-3">
        <p className="m-0 text-encre-douce">Ce dossier est introuvable, ou tu n'y as pas accès.</p>
        {defaut !== null && (
          <Link to={lienDocuments} onClick={viderFiltre} className={`${bouton} border border-encre/14 bg-white text-encre`}>
            Revenir aux documents
          </Link>
        )}
      </div>
    );
  } else {
    const chemin: Maillon[] = [...(fil.data?.ancetres ?? []), courant];
    const miens = (brouillons.data ?? []).filter((b) => b.kind === "document" && b.destination_id === courant.id);
    contenu = (
      <section aria-labelledby="t-dossier" className="flex flex-col gap-4">
        {chemin.length > 1 && (
          <nav aria-label="Dossiers">
            <ol className="m-0 flex list-none flex-wrap items-center gap-x-1 p-0 text-sm">
              {chemin.map((d, i) => {
                const dernier = i === chemin.length - 1;
                return (
                  <li key={d.id} className="flex min-w-0 items-center gap-1">
                    {dernier ? (
                      <span aria-current="page" className="font-bold text-encre [overflow-wrap:anywhere]">
                        {d.title}
                      </span>
                    ) : (
                      <Link
                        to={lienDossier(d)}
                        onClick={viderFiltre}
                        className="inline-flex min-h-11 items-center font-bold text-prune [overflow-wrap:anywhere] hover:underline focus-visible:outline-2 focus-visible:outline-prune"
                      >
                        {d.title}
                      </Link>
                    )}
                    {!dernier && (
                      <span aria-hidden="true" className="text-texte-discret">
                        ›
                      </span>
                    )}
                  </li>
                );
              })}
            </ol>
          </nav>
        )}

        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2 id="t-dossier" ref={titreDossier} tabIndex={-1} className="m-0 min-w-0 text-xl font-black text-encre [overflow-wrap:anywhere] focus:outline-none">
            {courant.title}
          </h2>
          {ecrivable && (
            <div className="flex w-full flex-wrap items-start gap-2 sm:w-auto">
              {!racines.includes(courant.id) && (
                <Link to={lienModifierDossier(projetId, courant.id)} className={`${bouton} border border-encre/14 bg-white text-encre`}>
                  Renommer ou déplacer <span className="sr-only">ce dossier</span>
                </Link>
              )}
              {!racines.includes(courant.id) && (
                <button
                  type="button"
                  aria-expanded={rangerDossier}
                  onClick={() => setRangerDossier((v) => !v)}
                  className={`${bouton} border border-encre/14 bg-white text-encre`}
                >
                  Ranger dans la Bibliothèque
                </button>
              )}
              {toutes.length > 0 && (
                <button
                  ref={declencheurSelection}
                  type="button"
                  aria-pressed={selection !== null}
                  onClick={() => {
                    if (selection === null) {
                      setSelection([]);
                      setRetourGeste("Sélection ouverte : coche des éléments, puis choisis un geste.");
                      window.setTimeout(() => barreSelection.current?.focus());
                    } else {
                      setSelection(null);
                      setRetourGeste("Sélection fermée.");
                    }
                  }}
                  className={`${bouton} border border-encre/14 bg-white text-encre`}
                >
                  Sélectionner
                </button>
              )}
              <MenuNouveau projetId={projetId} dossierId={courant.id} dansLaLentille={base !== undefined} />
            </div>
          )}
        </div>

        {rangerDossier && ecrivable && !racines.includes(courant.id) && (
          <RangerDansLaBibliotheque
            ids={[courant.id]}
            nom={`le dossier « ${courant.title} »`}
            onAnnuler={() => setRangerDossier(false)}
            onFini={(ranges, dossier) => {
              setRangerDossier(false);
              const item = ranges[0];
              if (item) navigate(`/library/folders/${item.id}`, { state: { annonce: `Dossier rangé dans la Bibliothèque : ${dossier.chemin}.` } });
            }}
          />
        )}

        {avis?.(courant.id)}

        {miens.length > 0 && <ContinuerLaRedaction brouillons={miens} lien={(b) => avecRetourAcademy(lienBrouillonDocument(projetId, courant.id, b), base !== undefined)} />}

        <div className="flex flex-wrap items-center gap-3">
          <SearchInput
            label="Filtrer par nom"
            className="min-w-0 flex-1 basis-56"
            value={filtre}
            onChange={(e) => {
              setFiltre(e.target.value);
              setAFiltre(true);
            }}
            placeholder="Filtrer par nom"
          />
          <SegmentedControl label="Trier" valeur={tri} onChange={changerTri} choix={TRIS.map(([t, libelle]) => ({ valeur: t, libelle }))} />
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <SegmentedControl
            label="Afficher"
            valeur={typeChoisi}
            onChange={(t) => changerParam("type", t === "tout" ? null : t)}
            choix={TYPES.map(([t, libelle]) => ({ valeur: t, libelle }))}
          />
          {extensions.length > 0 && (
            <label className="flex items-center gap-2 text-[15px] font-bold text-encre">
              Type de fichier
              <select
                value={fichier ?? ""}
                onChange={(e) => changerParam("extension", e.target.value || null)}
                className="min-h-11 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre focus-visible:outline-2 focus-visible:outline-prune"
              >
                <option value="">Tous les types</option>
                {extensions.map((e) => (
                  <option key={e} value={e}>
                    {e.toUpperCase()}
                  </option>
                ))}
              </select>
            </label>
          )}
          {courant.folders.length > 0 && hubId !== null && (
            <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-encre">
              <input
                type="checkbox"
                checked={garder}
                onChange={(e) => changerGarder(e.target.checked)}
                className="h-5 w-5 accent-prune focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
              />
              Garder les dossiers ouverts
            </label>
          )}
          {/* La v1 refuse la DEMANDE de zip au lecteur (`vaults#download` est gardé par l'écriture) : seule la demande lui est cachée, il garde l'archive prête et l'état. */}
          <TelechargerLeDossier dossierId={courant.id} archive={vueServeur?.archive ?? null} ecrivable={ecrivable} />
        </div>

        {dossier.data?.truncated && (
          <div className="rounded-lg bg-tuile-ble px-3 py-2 text-sm text-encre">
            <p className="m-0">La liste est coupée : ce dossier compte plus d'éléments que cet écran n'en affiche.</p>
          </div>
        )}

        {selection !== null && ecrivable && hubId !== null && (
          <div ref={barreSelection} tabIndex={-1} className="focus:outline-none">
            <BarreSelection
              projetId={projetId}
              vaultId={courant.id}
              hubId={hubId}
              ids={selection}
              nbDossiers={lignes.filter((l) => selection.includes(l.r.id) && l.type === "dossier").length}
              nom={selection.length === 1 ? (toutes.find((l) => l.r.id === selection[0])?.r.title ?? null) : null}
              sousDossiers={courant.folders.filter((d) => !selection.includes(d.id)).map((d) => ({ id: d.id, title: d.title }))}
              parent={chemin.length > 1 ? { id: chemin[chemin.length - 2]!.id, title: chemin[chemin.length - 2]!.title } : null}
              tout={lignes.length > 0 && lignes.every((l) => selection.includes(l.r.id))}
              onTout={() => setSelection(lignes.every((l) => selection.includes(l.r.id)) ? [] : lignes.map((l) => l.r.id))}
              onFini={(phrase) => {
                setSelection([]);
                setRetourGeste(phrase);
                window.setTimeout(() => barreSelection.current?.focus());
              }}
              onAnnuler={() => {
                setSelection(null);
                setRetourGeste("Sélection fermée.");
                window.setTimeout(() => declencheurSelection.current?.focus());
              }}
              annoncer={setRetourGeste}
            />
          </div>
        )}

        <DepotSurLaListe projetId={projetId} vaultId={courant.id} hubId={hubId ?? 0} actif={ecrivable && hubId !== null} annoncer={setRetourGeste}>
        {lignes.length === 0 ? (
          <p className="m-0 text-encre-douce">
            {motif ? (
              <>
                Aucun élément ne correspond à «{" "}<span className="[overflow-wrap:anywhere]">{motif}</span>{" "}».
              </>
            ) : filtreActif ? (
              "Aucun élément ne correspond à ce filtre."
            ) : (
              "Ce dossier est vide."
            )}
          </p>
        ) : (
          <ul className="m-0 list-none border-t border-encre/10 p-0">
            {lignes.map((l) => (
              <LigneCoffre
                key={l.r.id}
                ligne={l}
                lienDossier={lienDossier}
                lienDocument={(d) => lienDuDocument(projetId, d)}
                lienFichier={(f) => lienDuFichier(projetId, f)}
                lienLien={(x) => lienDuLienCloud(projetId, x)}
                ouvrirDossier={viderFiltre}
                coche={selection === null ? null : selection.includes(l.r.id)}
                onCocher={(v) => setSelection((cur) => (cur ?? []).filter((x) => x !== l.r.id).concat(v ? [l.r.id] : []))}
                ouvert={l.type === "dossier" ? ouverts.includes(l.r.id) : null}
                onBasculer={(o) => basculer(l.r as Dossier, o)}
                rang={rangDe(l.r.id)}
                apercu={
                  l.type === "dossier" && ouverts.includes(l.r.id) && hubId !== null ? (
                    <ApercuDossier
                      id={l.r.id}
                      hubId={hubId}
                      rendre={(x) => (
                        <LigneCoffre
                          key={x.r.id}
                          ligne={x}
                          lienDossier={lienDossier}
                          lienDocument={(d) => lienDuDocument(projetId, d)}
                          lienFichier={(f) => lienDuFichier(projetId, f)}
                          lienLien={(y) => lienDuLienCloud(projetId, y)}
                          ouvrirDossier={viderFiltre}
                          coche={null}
                          onCocher={() => undefined}
                          ouvert={null}
                          onBasculer={() => undefined}
                          rang={null}
                          apercu={null}
                        />
                      )}
                    />
                  ) : null
                }
              />
            ))}
          </ul>
        )}
        </DepotSurLaListe>
      </section>
    );
  }

  return (
    <div ref={cadre} tabIndex={-1} className="flex max-w-page flex-col gap-5 pb-10 focus:outline-none">
      {enTete !== undefined ? (
        enTete
      ) : (
        <DocumentsEnTete
          nom={fiche.data?.name ?? ligne?.name ?? null}
          outils={fiche.data?.tools ?? []}
          nomDocuments={outil?.name ?? coffres.find((t) => t.enabled)?.name ?? "Documents"}
          lectureSeule={lectureSeule}
          archive={archive}
          titre={titre}
        />
      )}
      <p role="status" className="sr-only">
        {retourGeste || arrivee || annonce}
      </p>
      {contenu}
    </div>
  );
}

// Le menu « + Nouveau » de la v1 : ses quatre entrées ouvrent leurs écrans v2
// dans ce dossier.
// Sous sm, le panneau s'insère dans la page (jamais hors écran à 320 px) ;
// au-dessus, il flotte sous le bouton. Il se ferme à Échap (focus rendu au
// bouton), à un clic dehors, et dès que le focus quitte le menu : il ne
// recouvre jamais les contrôles qu'on atteint ensuite.
function MenuNouveau({ projetId, dossierId, dansLaLentille }: { projetId: number; dossierId: number; dansLaLentille: boolean }) {
  const menu = useRef<HTMLDetailsElement>(null);
  const bascule = useRef<HTMLElement>(null);
  const entree =
    "flex min-h-11 items-center rounded-lg px-3 text-[15px] font-bold text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune";

  useEffect(() => {
    const dehors = (e: MouseEvent) => {
      if (menu.current?.open && !menu.current.contains(e.target as Node)) menu.current.open = false;
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, []);

  return (
    <details
      ref={menu}
      className="relative w-full sm:w-auto"
      onKeyDown={(e) => {
        if (e.key !== "Escape" || !menu.current?.open) return;
        e.preventDefault();
        menu.current.open = false;
        bascule.current?.focus();
      }}
      onBlur={(e) => {
        if (menu.current?.open && !e.currentTarget.contains(e.relatedTarget as Node | null)) menu.current.open = false;
      }}
    >
      <summary ref={bascule} className={`${bouton.replace("rounded-full", "rounded-icone")} cursor-pointer list-none bg-vert-action px-4 text-white hover:bg-vert-action-fort [&::-webkit-details-marker]:hidden`}>
        <span aria-hidden="true" className="mr-1">
          +
        </span>
        Nouveau{" "}
        <span className="sr-only">dans ce dossier</span>
      </summary>
      <ul className="static m-0 mt-2 w-full list-none rounded-xl border border-encre/10 bg-white p-2 shadow-lg sm:absolute sm:right-0 sm:top-full sm:z-20 sm:w-60">
        <li>
          <Link to={avecRetourAcademy(lienNouveauDocument(projetId, dossierId), dansLaLentille)} className={entree}>
            Document
          </Link>
        </li>
        <li>
          <Link to={avecRetourAcademy(lienEnvoyerFichiers(projetId, dossierId), dansLaLentille)} className={entree}>
            Fichiers
          </Link>
        </li>
        <li>
          <Link to={avecRetourAcademy(lienNouveauLienCloud(projetId, dossierId), dansLaLentille)} className={entree}>
            Lien cloud
          </Link>
        </li>
        <li>
          <Link to={avecRetourAcademy(lienNouveauDossier(projetId, dossierId), dansLaLentille)} className={entree}>
            Dossier
          </Link>
        </li>
      </ul>
    </details>
  );
}

const texteSeul = (html: string) => {
  const t = new DOMParser().parseFromString(html, "text/html").body.textContent ?? "";
  const net = t.replace(/\s+/g, " ").trim();
  return net.length > 90 ? `${net.slice(0, 89)}…` : net;
};

// « Continuer la rédaction… » : mes brouillons de ce dossier, comme en v1.
function ContinuerLaRedaction({ brouillons, lien }: { brouillons: Brouillon[]; lien: (id: number) => string }) {
  return (
    <section aria-labelledby="t-brouillons" className="rounded-xl border border-prune/20 bg-tuile-lavande p-4">
      <h3 id="t-brouillons" className="m-0 text-sm font-bold text-encre">
        Continuer la rédaction…
      </h3>
      <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0">
        {brouillons.map((b) => (
          <li key={b.id} className="flex flex-wrap items-baseline gap-x-2">
            <Link
              to={lien(b.id)}
              className="inline-flex min-h-11 items-center font-bold text-encre [overflow-wrap:anywhere] hover:underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              {b.title?.trim() || "Sans titre"}
            </Link>
            {b.scheduled && b.publish_at && (
              <span className="text-sm text-prune">
                Publication le {dateLongue(b.publish_at).toLowerCase()} à {heure(b.publish_at)}
              </span>
            )}
            <span className="min-w-0 text-sm text-texte-discret [overflow-wrap:anywhere]">{texteSeul(b.body)}</span>
          </li>
        ))}
      </ul>
    </section>
  );
}

const etire =
  "text-encre no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune";

type PropsLigne = {
  ligne: Ligne;
  lienDossier: (d: Dossier) => string;
  lienDocument: (id: number) => string;
  lienFichier: (id: number) => string;
  lienLien: (id: number) => string;
  ouvrirDossier: () => void;
  // En mode « Sélectionner » : la case de la ligne (null hors du mode).
  coche: boolean | null;
  onCocher: (v: boolean) => void;
  // Un dossier se déplie en place : null pour tout autre élément.
  ouvert: boolean | null;
  onBasculer: (ouvrir: boolean) => void;
  // « Rangés à la main » : monter, descendre, glisser (null hors de ce tri, ou en lecture seule).
  rang: Rang | null;
  apercu: ReactNode;
};

type Rang = {
  monter: () => void;
  descendre: () => void;
  premier: boolean;
  dernier: boolean;
  glisse: { debut: () => void; fin: () => void; survole: () => boolean; depose: () => void };
};

function LigneCoffre({ ligne, lienDossier, lienDocument, lienFichier, lienLien, ouvrirDossier, coche, onCocher, ouvert, onBasculer, rang, apercu }: PropsLigne) {
  const r = ligne.r;
  let genre: string;
  let detail: string | null = null;
  let legende: string | null = null;
  let lienExterne: URL | null = null;
  if (ligne.type === "dossier") {
    genre = "Dossier";
  } else if (ligne.r.recordable_type === "Document") {
    genre = "Document";
  } else if (ligne.r.recordable_type === "Upload") {
    const f = ligne.r.file;
    genre = genreDeFichier(f?.filename);
    detail = f ? taille(f.byte_size) : null;
    legende = ligne.r.caption;
  } else {
    genre = "Lien cloud";
    lienExterne = lienSur(ligne.r.cloud_link.url);
    detail = lienExterne?.hostname ?? null;
  }

  return (
    <li
      className="relative flex min-h-16 flex-wrap items-center gap-x-3 gap-y-1 border-b border-encre/10 py-3 hover:bg-survol-liste"
      data-type={r.recordable_type}
      draggable={rang ? true : undefined}
      onDragStart={
        rang
          ? (e) => {
              e.dataTransfer.setData(TYPE_LIGNE, String(r.id));
              e.dataTransfer.effectAllowed = "move";
              rang.glisse.debut();
            }
          : undefined
      }
      onDragEnd={rang ? rang.glisse.fin : undefined}
      onDragOver={
        rang
          ? (e) => {
              if (rang.glisse.survole()) {
                e.preventDefault();
                e.dataTransfer.dropEffect = "move";
              }
            }
          : undefined
      }
      onDrop={
        rang
          ? (e) => {
              if (!rang.glisse.survole()) return;
              e.preventDefault();
              e.stopPropagation();
              rang.glisse.depose();
            }
          : undefined
      }
    >
      {coche !== null && (
        <label className="relative z-10 inline-flex h-11 w-11 flex-none cursor-pointer items-center justify-center">
          <input
            type="checkbox"
            checked={coche}
            onChange={(e) => onCocher(e.target.checked)}
            aria-label={`Sélectionner ${r.title}`}
            className="h-5 w-5 accent-prune focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
          />
        </label>
      )}
      {ouvert !== null && (
        <button
          type="button"
          aria-expanded={ouvert}
          aria-label={`${ouvert ? "Replier" : "Ouvrir"} le dossier ${r.title}`}
          onClick={() => onBasculer(!ouvert)}
          className="relative z-10 inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune"
        >
          <span aria-hidden="true">{ouvert ? "▾" : "▸"}</span>
        </button>
      )}
      <IconeType type={r.recordable_type} />
      <div className="min-w-0 flex-1">
        <p className="m-0 font-bold leading-snug [overflow-wrap:anywhere]">
          {ligne.type === "dossier" ? (
            <Link to={lienDossier(ligne.r)} onClick={ouvrirDossier} className={etire}>
              {r.title}
            </Link>
          ) : (
            <Link to={r.recordable_type === "Document" ? lienDocument(r.id) : r.recordable_type === "Upload" ? lienFichier(r.id) : lienLien(r.id)} className={etire}>
              {r.title}
            </Link>
          )}
        </p>
        <p className="m-0 text-sm text-texte-discret [overflow-wrap:anywhere]">
          {genre}
          {detail && ` · ${detail}`}
          <span className="sm:hidden"> · ajouté {ilYa(r.created_at)}</span>
        </p>
        {legende && <p className="m-0 text-sm text-encre-douce [overflow-wrap:anywhere]">{legende}</p>}
      </div>
      <span className="hidden flex-none text-xs text-texte-discret sm:inline">Ajouté {ilYa(r.created_at)}</span>
      {rang && (
        <span className="relative z-10 flex flex-none items-center gap-1">
          <button
            type="button"
            data-rang={`${r.id}-monter`}
            aria-label={`Monter ${r.title}`}
            aria-disabled={rang.premier || undefined}
            onClick={rang.monter}
            className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-prune"
          >
            <span aria-hidden="true">▲</span>
          </button>
          <button
            type="button"
            data-rang={`${r.id}-descendre`}
            aria-label={`Descendre ${r.title}`}
            aria-disabled={rang.dernier || undefined}
            onClick={rang.descendre}
            className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-prune"
          >
            <span aria-hidden="true">▼</span>
          </button>
        </span>
      )}
      {lienExterne && (
        <a
          href={lienExterne.href}
          target="_blank"
          rel="noopener noreferrer"
          aria-label={`Ouvrir le lien ${r.title} (nouvel onglet)`}
          className="relative z-10 ml-14 inline-flex min-h-11 basis-full items-center gap-1 self-start rounded-lg px-2 text-sm font-bold text-prune hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune sm:ml-0 sm:basis-auto sm:self-center"
        >
          Ouvrir le lien
          <span aria-hidden="true">↗</span>
        </a>
      )}
      {apercu}
    </li>
  );
}

// Le contenu d'un dossier ouvert en place : ses sous-dossiers et ses éléments,
// lus comme le dossier lui-même (même requête, donc partagée avec son écran).
function ApercuDossier({ id, hubId, rendre }: { id: number; hubId: number; rendre: (l: Ligne) => ReactNode }) {
  const q = useDossier(id, hubId);
  const v = q.data?.vault;
  const lignes: Ligne[] = v ? [...v.folders.map((r) => ({ type: "dossier" as const, r })), ...v.items.map((r) => ({ type: "element" as const, r }))] : [];
  return (
    <div className="relative ml-6 basis-full border-l border-encre/10 pl-3">
      {q.isPending ? (
        <p role="status" className="m-0 py-2 text-sm text-texte-discret">
          Chargement du dossier…
        </p>
      ) : q.isError ? (
        <p role="alert" className="m-0 py-2 text-sm text-encre-douce">
          Impossible de charger ce dossier.
        </p>
      ) : lignes.length === 0 ? (
        <p className="m-0 py-2 text-sm text-encre-douce">Ce dossier est vide.</p>
      ) : (
        <ul className="m-0 list-none p-0">{lignes.map(rendre)}</ul>
      )}
    </div>
  );
}

// « Télécharger ce dossier » : le zip se fabrique par la route v1 (la porte
// /ouvrir pose le hub du dossier, puis ramène ici avec son message). Prête,
// l'archive se télécharge directement ; en préparation, on le dit et on relit.
function TelechargerLeDossier({ dossierId, archive, ecrivable }: { dossierId: number; archive: ArchiveDossier | null; ecrivable: boolean }) {
  if (!archive) return null;
  const lien = "inline-flex min-h-11 items-center rounded-lg px-2 text-[15px] font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune";
  const demande = `${ouvrirRecording(dossierId)}?intent=telecharger`;
  // En préparation : l'état se dit à tous ; « Télécharger ce dossier » reste là à côté pour qui écrit (comme la v1).
  if (archive.state === "preparing")
    return (
      <span className="inline-flex flex-wrap items-center gap-2">
        <span role="status" className="inline-flex min-h-11 items-center text-[15px] text-encre-douce">
          L'archive de ce dossier est en préparation…
        </span>
        {ecrivable && (
          <a href={demande} className={lien}>
            Télécharger ce dossier
          </a>
        )}
      </span>
    );
  if (archive.state === "ready" && archive.file?.download_url)
    return (
      <span className="inline-flex flex-wrap items-center gap-2">
        <a href={archive.file.download_url} className={lien}>
          Télécharger l'archive ({taille(archive.file.byte_size)})
        </a>
        {ecrivable && (
          <a href={demande} className={`${lien} font-normal`}>
            Préparer une nouvelle archive
          </a>
        )}
      </span>
    );
  // Ni prête ni en préparation (aucune, ou disparue) : seule la demande reste, donc rien pour le lecteur.
  if (!ecrivable) return null;
  return (
    <a href={demande} className={lien}>
      {archive.state === "missing" ? "Préparer à nouveau l'archive de ce dossier" : "Télécharger ce dossier"}
    </a>
  );
}

const ICONES = {
  Vault: "M4 7a1 1 0 0 1 1-1h4l2 2h8a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1z",
  Document: "M7 3h7l4 4v13a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM14 3v4h4M9 12h6M9 16h6",
  Upload: "M16.5 6.5 9 14a2 2 0 0 0 2.8 2.8l7.6-7.6a4 4 0 0 0-5.7-5.7L6 11.2a6 6 0 0 0 8.5 8.5L20 14",
  CloudLink: "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1",
} as const;

function IconeType({ type }: { type: keyof typeof ICONES }) {
  return (
    <span aria-hidden="true" className="inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg border border-encre/10 bg-fond-vide text-texte-discret">
      <svg width={20} height={20} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.75} strokeLinecap="round" strokeLinejoin="round">
        <path d={ICONES[type]} />
      </svg>
    </span>
  );
}
