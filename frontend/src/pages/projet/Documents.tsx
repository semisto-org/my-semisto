import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCoffre, useDossierSeul, useFicheProjet, type Dossier, type ElementCoffre } from "../../api/documents";
import { useMesProjets } from "../../api/myProjects";
import { ilYa } from "../../lib/dates";
import { ouvrirProjet, ouvrirRecording } from "../../lib/v1";
import { DocumentsEnTete } from "./DocumentsEnTete";

// L'onglet Documents d'un projet : son coffre « Docs & fichiers », d'après
// l'écran v1 (vaults/show). Les dossiers s'ouvrent ici ; un document, un
// fichier ou un lien cloud s'ouvre dans la v1, comme ses gestes d'écriture.
// L'ordre reste celui de la v1 : les dossiers, puis les documents, les
// fichiers et les liens, triés par nom ou du plus récent au plus ancien.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold no-underline focus-visible:outline-2 focus-visible:outline-brand-600";

type Tri = "nom" | "date";
type Ligne = { type: "dossier"; r: Dossier } | { type: "element"; r: ElementCoffre };

const RANG = { Vault: 0, Document: 1, Upload: 2, CloudLink: 3 } as const;

const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

// Le chemin de la racine jusqu'au dossier demandé, ou null s'il n'est pas dans l'arbre.
export function cheminVers(racine: Dossier, id: number): Dossier[] | null {
  if (racine.id === id) return [racine];
  for (const sous of racine.folders ?? []) {
    const suite = cheminVers(sous, id);
    if (suite) return [racine, ...suite];
  }
  return null;
}

const nombre = new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 1 });
export function taille(octets: number): string {
  if (octets < 1024) return `${octets} octet${octets > 1 ? "s" : ""}`;
  if (octets < 1024 ** 2) return `${nombre.format(octets / 1024)} Ko`;
  if (octets < 1024 ** 3) return `${nombre.format(octets / 1024 ** 2)} Mo`;
  return `${nombre.format(octets / 1024 ** 3)} Go`;
}

function typeDeFichier(nom: string, contentType: string | null): string {
  const ext = /\.([a-z0-9]{1,8})$/i.exec(nom)?.[1];
  if (ext) return ext.toUpperCase();
  const sous = contentType?.split("/")[1];
  return sous ? sous.toUpperCase() : "";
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

function nombreElements(d: Dossier): string | null {
  if (!d.folders || !d.items) return null;
  const n = d.folders.length + d.items.length;
  return n === 0 ? "vide" : `${n} élément${n > 1 ? "s" : ""}`;
}

export function Documents() {
  const { id, dossierId } = useParams();
  const projetId = Number(id);
  const demande = dossierId ? Number(dossierId) : null;
  const [params, setParams] = useSearchParams();
  const tri: Tri = params.get("tri") === "date" ? "date" : "nom";
  const [filtre, setFiltre] = useState("");
  const titre = useRef<HTMLHeadingElement>(null);
  const titreDossier = useRef<HTMLHeadingElement>(null);

  const projets = useMesProjets("tous");
  const ligne = projets.data?.projets.find((p) => p.id === projetId) ?? null;
  const hubId = ligne?.hub_id ?? null;
  const fiche = useFicheProjet(projetId, hubId);
  const outil = fiche.data?.tools.find((t) => t.kind === "vault" && t.enabled && t.root_recording_id) ?? null;
  const racineId = outil?.root_recording_id ?? null;
  const coffre = useCoffre(racineId, hubId);

  // Le dossier affiché : la racine, un dossier de l'arbre, ou (arbre tronqué)
  // le dossier lu seul, à condition qu'il soit bien de ce projet.
  const racine = coffre.data?.vault ?? null;
  const cible = demande ?? racineId;
  const chemin = racine && cible !== null ? cheminVers(racine, cible) : null;
  const bout = chemin?.at(-1);
  const dansLArbre = bout?.items ? bout : null;
  const aLireSeul = !!racine && !dansLArbre && !!coffre.data?.truncated && cible !== null;
  const seul = useDossierSeul(aLireSeul ? cible : null, hubId);
  const seulValide = seul.data && seul.data.bucket_id === projetId ? seul.data : null;
  const courant = dansLArbre ?? seulValide;
  const fil: (Dossier | null)[] = dansLArbre ? (chemin ?? []) : seulValide && racine ? (chemin ?? [racine, null, seulValide]) : [];

  const ecrivable = fiche.data ? fiche.data.writable && fiche.data.status !== "archived" : false;
  const lectureSeule = fiche.data ? !ecrivable : !!(ligne && (ligne.read_only || ligne.archived));

  const changerTri = (t: Tri) => {
    const suivant = new URLSearchParams(params);
    if (t === "nom") suivant.delete("tri");
    else suivant.set("tri", t);
    setParams(suivant, { replace: true });
  };

  // Un autre dossier : on repart sans filtre, et le focus va sur son titre
  // une fois qu'il est affiché (jamais au premier chargement de la page).
  const premier = useRef(true);
  const focaliser = useRef(false);
  useEffect(() => {
    if (premier.current) {
      premier.current = false;
      return;
    }
    setFiltre("");
    focaliser.current = true;
  }, [demande]);
  useEffect(() => {
    if (focaliser.current && courant && titreDossier.current) {
      focaliser.current = false;
      titreDossier.current.focus();
    }
  }, [courant]);

  const lignes = useMemo<Ligne[]>(() => {
    if (!courant) return [];
    const motif = plat(filtre.trim());
    const toutes: Ligne[] = [
      ...(courant.folders ?? []).map((r) => ({ type: "dossier" as const, r })),
      ...(courant.items ?? []).map((r) => ({ type: "element" as const, r })),
    ];
    return toutes
      .filter((l) => !motif || plat(l.r.title).includes(motif))
      .sort((a, b) => {
        const rang = RANG[a.r.recordable_type] - RANG[b.r.recordable_type];
        if (rang !== 0) return rang;
        if (tri === "date") return b.r.created_at.localeCompare(a.r.created_at);
        return a.r.title.localeCompare(b.r.title, "fr", { sensitivity: "base", numeric: true });
      });
  }, [courant, filtre, tri]);

  const motif = filtre.trim();
  const annonce = courant && motif
    ? lignes.length === 0
      ? `Aucun élément ne correspond à « ${motif} ».`
      : `${lignes.length} élément${lignes.length > 1 ? "s" : ""}.`
    : "";

  const enEchec = [projets, fiche, coffre, seul].filter((q) => q.isError);
  const reessayer = () => void Promise.all(enEchec.map((q) => q.refetch())).finally(() => titre.current?.focus());
  const introuvable = (e: unknown) => e instanceof ApiError && (e.status === 404 || e.status === 403);
  const lienDocuments = `/projets/${projetId}/documents${params.toString() ? `?${params}` : ""}`;
  const lienDossier = (d: Dossier) => (d.id === racineId ? lienDocuments : `/projets/${projetId}/documents/${d.id}${params.toString() ? `?${params}` : ""}`);

  let contenu: ReactNode;
  if (projets.isPending || (hubId !== null && fiche.isPending) || (racineId !== null && coffre.isPending) || (aLireSeul && seul.isPending)) {
    contenu = (
      <p role="status" className="m-0 text-loam-500">
        Chargement des documents…
      </p>
    );
  } else if (enEchec.length > 0 && !enEchec.every((q) => introuvable(q.error))) {
    contenu = (
      <div role="alert" className="flex flex-wrap items-center gap-3">
        <p className="m-0">Impossible de charger les documents.</p>
        <button type="button" onClick={reessayer} className={`${bouton} bg-brand-600 px-4 text-white`}>
          Réessayer
        </button>
      </div>
    );
  } else if (!ligne || fiche.isError) {
    contenu = <p className="m-0 text-loam-700">Ce projet est introuvable, ou tu n'y as pas accès.</p>;
  } else if (!outil) {
    contenu = (
      <p className="m-0 text-loam-700">
        Ce projet n'a pas d'outil Documents.{" "}
        <a href={ouvrirProjet(projetId)} className="font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
          Ouvrir le projet dans l'ancienne version
        </a>
      </p>
    );
  } else if (!courant) {
    contenu = (
      <div className="flex flex-wrap items-center gap-3">
        <p className="m-0 text-loam-700">Ce dossier est introuvable, ou tu n'y as pas accès.</p>
        <Link to={lienDocuments} className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
          Revenir aux documents
        </Link>
      </div>
    );
  } else {
    contenu = (
      <section aria-labelledby="t-dossier" className="flex flex-col gap-4">
        {fil.length > 1 && (
          <nav aria-label="Dossiers">
            <ol className="m-0 flex list-none flex-wrap items-center gap-x-1 p-0 text-sm">
              {fil.map((d, i) => {
                const dernier = i === fil.length - 1;
                return (
                  <li key={d ? d.id : "ellipse"} className="flex min-w-0 items-center gap-1">
                    {d === null ? (
                      <span className="text-loam-600">…</span>
                    ) : dernier ? (
                      <span aria-current="page" className="font-bold text-loam-800 [overflow-wrap:anywhere]">
                        {d.title}
                      </span>
                    ) : (
                      <Link
                        to={lienDossier(d)}
                        className="inline-flex min-h-11 items-center font-bold text-brand-700 [overflow-wrap:anywhere] hover:underline focus-visible:outline-2 focus-visible:outline-brand-600"
                      >
                        {d.title}
                      </Link>
                    )}
                    {!dernier && (
                      <span aria-hidden="true" className="text-loam-500">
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
          <h2 id="t-dossier" ref={titreDossier} tabIndex={-1} className="m-0 min-w-0 text-xl font-black text-brand-800 [overflow-wrap:anywhere] focus:outline-none">
            {courant.title}
          </h2>
          {ecrivable && (
            <div className="flex flex-wrap gap-2">
              <a href={`${ouvrirRecording(courant.id)}?geste=nouveau_document`} className={`${bouton} bg-brand-600 px-4 text-white`}>
                <span aria-hidden="true" className="mr-1">+</span>Nouveau document
              </a>
              <a href={ouvrirRecording(courant.id)} className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
                Ajouter un fichier
              </a>
              <a href={ouvrirRecording(courant.id)} className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
                Nouveau dossier
              </a>
            </div>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <label className="flex min-w-0 flex-1 basis-56 items-center">
            <span className="sr-only">Filtrer par nom</span>
            <input
              type="search"
              value={filtre}
              onChange={(e) => setFiltre(e.target.value)}
              placeholder="Filtrer par nom"
              className="min-h-11 w-full rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 focus-visible:outline-2 focus-visible:outline-brand-600"
            />
          </label>
          <div role="group" aria-label="Trier" className="flex gap-1 rounded-xl bg-loam-100 p-1">
            {(
              [
                ["nom", "Par nom"],
                ["date", "Récents"],
              ] as [Tri, string][]
            ).map(([t, libelle]) => (
              <button
                key={t}
                type="button"
                aria-pressed={tri === t}
                onClick={() => changerTri(t)}
                className={`${bouton} min-h-10 ${tri === t ? "bg-white text-brand-800 shadow-sm" : "text-loam-600 hover:text-brand-800"}`}
              >
                {libelle}
              </button>
            ))}
          </div>
        </div>

        {lignes.length === 0 ? (
          <p className="m-0 text-loam-700">
            {motif ? (
              <>
                Aucun élément ne correspond à «{" "}<span className="[overflow-wrap:anywhere]">{motif}</span>{" "}».
              </>
            ) : (
              "Ce dossier est vide."
            )}
          </p>
        ) : (
          <ul className="m-0 list-none border-t border-loam-900/10 p-0">
            {lignes.map((l) => (
              <LigneCoffre key={l.r.id} ligne={l} lienDossier={lienDossier} />
            ))}
          </ul>
        )}

        <p className="m-0">
          <a href={ouvrirRecording(courant.id)} className="inline-flex min-h-11 items-center text-sm font-bold text-loam-600 underline hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600">
            Ouvrir dans l'ancienne version
          </a>
        </p>
      </section>
    );
  }

  return (
    <div className="flex max-w-[1280px] flex-col gap-5 pb-10">
      <DocumentsEnTete projetId={projetId} nom={fiche.data?.name ?? ligne?.name ?? null} outils={fiche.data?.tools ?? []} lectureSeule={lectureSeule} titre={titre} />
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {contenu}
    </div>
  );
}

const etire =
  "text-loam-900 no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600";

function LigneCoffre({ ligne, lienDossier }: { ligne: Ligne; lienDossier: (d: Dossier) => string }) {
  const r = ligne.r;
  let genre: string;
  let detail: string | null = null;
  let lienExterne: URL | null = null;
  if (ligne.type === "dossier") {
    genre = "Dossier";
    detail = nombreElements(ligne.r);
  } else if (ligne.r.recordable_type === "Document") {
    genre = "Document";
  } else if (ligne.r.recordable_type === "Upload") {
    const f = ligne.r.file;
    const type = f ? typeDeFichier(f.filename, f.content_type) : "";
    genre = type ? `Fichier ${type}` : "Fichier";
    detail = f ? taille(f.byte_size) : null;
  } else {
    genre = "Lien cloud";
    lienExterne = lienSur(ligne.r.cloud_link.url);
    detail = lienExterne?.hostname ?? null;
  }

  return (
    <li className="relative flex min-h-16 items-center gap-3 border-b border-loam-900/10 py-3 hover:bg-loam-50" data-type={r.recordable_type}>
      <IconeType type={r.recordable_type} />
      <div className="min-w-0 flex-1">
        <p className="m-0 font-bold leading-snug [overflow-wrap:anywhere]">
          {ligne.type === "dossier" ? (
            <Link to={lienDossier(ligne.r)} className={etire}>
              {r.title}
            </Link>
          ) : (
            <a href={ouvrirRecording(r.id)} className={etire}>
              {r.title}
            </a>
          )}
        </p>
        <p className="m-0 text-sm text-loam-600 [overflow-wrap:anywhere]">
          {genre}
          {detail && ` · ${detail}`}
          <span className="sm:hidden"> · ajouté {ilYa(r.created_at)}</span>
        </p>
      </div>
      <span className="hidden flex-none text-xs text-loam-600 sm:inline">Ajouté {ilYa(r.created_at)}</span>
      {lienExterne && (
        <a
          href={lienExterne.href}
          target="_blank"
          rel="noopener noreferrer"
          aria-label={`Ouvrir le lien ${r.title} (nouvel onglet)`}
          className="relative z-10 inline-flex min-h-11 flex-none items-center gap-1 rounded-lg px-2 text-sm font-bold text-brand-700 hover:bg-loam-100 focus-visible:outline-2 focus-visible:outline-brand-600"
        >
          Ouvrir le lien
          <span aria-hidden="true">↗</span>
        </a>
      )}
    </li>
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
    <span aria-hidden="true" className="inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg border border-loam-900/10 bg-loam-50 text-loam-600">
      <svg width={20} height={20} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.75} strokeLinecap="round" strokeLinejoin="round">
        <path d={ICONES[type]} />
      </svg>
    </span>
  );
}
