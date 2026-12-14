import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { useEpingler, useMesProjets, type Projet, type VueProjets } from "../api/myProjects";
import { useCreerDossier, useMesDossiers, useOrdonnerDossiers, useRanger, type DossierLigne } from "../api/projectFolders";
import { ilYa } from "../lib/dates";
import { Avatar } from "../ui/Avatar";
import { ListeCherchable } from "../ui/ListeCherchable";
import { SegmentedControl } from "../ui/Champs";
import { useAnnonceDArrivee } from "./projet/annonceDArrivee";
import { ALire } from "./projet/ALire";
import { BandeauQG, DepuisUnModele, MisEnAvant, PersonnesActives, RecemmentVisites } from "./projet/BandeauxAccueil";
import { GoutteDeTeinte } from "./projet/Teinte";

// La liste des projets v2, d'après la maquette : « Mes projets » par défaut
// (ceux dont je fais partie), « Tous les projets » pour parcourir le reste en
// lecture ; les projets épinglés en tête, le point jaune quand un autre a agi
// depuis ma dernière visite, les archivés repliés en bas. Tous mes hubs
// réunis ; le filtre par hub n'apparaît que si j'en ai plusieurs.
// Pas de fil d'Ariane (page principale), pas de compte à côté des titres.

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
// The create gesture keeps the 8 px radius of the design system (DESIGN.md, Button variant="create"), not the pill.
const boutonCreer =
  "inline-flex min-h-11 items-center justify-center rounded-icone px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-[29px]";
const discret = "m-0 text-sm text-loam-600";
const raccourci =
  "inline-flex min-h-11 items-center rounded-full px-3 text-sm font-medium text-loam-700 no-underline hover:bg-white hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600";

const plat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

export function Projets() {
  const [params, setParams] = useSearchParams();
  const vue: VueProjets = params.get("vue") === "tous" ? "tous" : "miens";
  const requete = useMesProjets(vue);
  const [recherche, setRecherche] = useState("");
  const [hubsEteints, setHubsEteints] = useState<Set<number>>(new Set());
  const [annonce, setAnnonce] = useState("");
  const [focusEtoile, setFocusEtoile] = useState<{ id: number; starred: boolean } | null>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const epingler = useEpingler();
  const dossiersRequete = useMesDossiers();
  const [dossierOuvert, setDossierOuvert] = useState(false);
  const [focusDossier, setFocusDossier] = useState<number | null>(null);
  const declencheurDossier = useRef<HTMLButtonElement>(null);
  const ranger = useRanger();
  const ordonner = useOrdonnerDossiers();
  // La carte dont le panneau « Ranger dans… » est ouvert, et celle qu'on glisse.
  const [rangementOuvert, setRangementOuvert] = useState<number | null>(null);
  const [glisse, setGlisse] = useState<Projet | null>(null);
  const [erreurRangement, setErreurRangement] = useState<{ id: number; texte: string; n: number } | null>(null);
  const [focusOrdre, setFocusOrdre] = useState<{ id: number; sens: "avant" | "apres" } | null>(null);

  const donnees = requete.data;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);

  const visibles = useMemo(() => {
    const motif = plat(recherche.trim());
    return (donnees?.projets ?? []).filter(
      (p) => !hubsEteints.has(p.hub_id) && (!motif || plat(`${p.name} ${p.resume ?? ""}`).includes(motif)),
    );
  }, [donnees, recherche, hubsEteints]);

  // Les dossiers de mes hubs, filtrés par les mêmes pastilles de hub que les projets.
  const dossiers = (dossiersRequete.data ?? []).filter((f) => !hubsEteints.has(f.hub_id));

  // Un dossier qu'on vient de créer prend le focus, une fois la rangée relue.
  useEffect(() => {
    if (focusDossier === null) return;
    const lien = document.querySelector<HTMLAnchorElement>(`[data-dossier="${focusDossier}"]`);
    if (!lien) return;
    lien.focus();
    setFocusDossier(null);
  }, [dossiers, focusDossier]);

  // Les bandeaux de l'accueil v1 (QG, projets mis en avant, personnes actives, modèles) coiffent
  // « Mes projets » ; ils se taisent pendant une recherche, et dans « Tous les projets » (l'annuaire
  // les range dans ses groupes). Un projet montré en haut ne revient pas dans les listes.
  const accueil = donnees?.accueil;
  const duHubAllume = <T extends { hub_id: number }>(l: T[] | undefined) => (l ?? []).filter((x) => !hubsEteints.has(x.hub_id));
  const bandeaux = vue === "miens" && !recherche.trim();
  const qgs = bandeaux ? duHubAllume(accueil?.qg) : [];
  const enAvant = bandeaux ? duHubAllume(accueil?.mis_en_avant) : [];
  const enHaut = new Set([...qgs, ...enAvant].map((p) => p.id));
  const personnesActives = vue === "miens" ? duHubAllume(accueil?.actifs) : [];
  const modeles = vue === "miens" ? duHubAllume(accueil?.modeles) : [];
  const recents = bandeaux ? duHubAllume(accueil?.recents) : [];
  // « À lire » : la file de chaque hub allumé ; elle se tait pendant une recherche et dans l'annuaire, comme les bandeaux.
  const hubsALire = bandeaux ? (donnees?.hubs ?? []).filter((h) => !hubsEteints.has(h.id)) : [];
  const epingles = visibles.filter((p) => p.starred && !p.archived && !enHaut.has(p.id));
  const actifs = visibles.filter((p) => !p.starred && !p.archived && !enHaut.has(p.id));
  const archives = visibles.filter((p) => p.archived);
  // Un lien « Gérer… » par hub qui a des projets archivés : la page lit ?hub=.
  const hubsDesArchives = (donnees?.hubs ?? []).filter((h) => archives.some((p) => p.hub_id === h.id));
  const filtre = hubsEteints.size > 0;
  const motif = recherche.trim();
  // Ce que dit la zone d'annonce pendant une recherche : le nombre trouvé.
  const compte = visibles.length === 0 ? (motif ? `Aucun projet ne correspond à « ${motif} ».` : "Aucun projet.") : `${visibles.length} projet${visibles.length > 1 ? "s" : ""}.`;
  const resultat = motif || filtre ? `${filtre ? "Vue filtrée. " : ""}${compte}` : "";

  // Une annonce d'épingle cède la place dès que la recherche ou le filtre change.
  useEffect(() => setAnnonce(""), [resultat]);

  // « … est à la corbeille. » : l'écran des réglages le laisse ; il est dit à
  // l'arrivée, le focus posé sur le titre.
  useAnnonceDArrivee(Boolean(donnees), titre, setAnnonce);

  // Après une épingle, la carte change de groupe : on rend le focus à son étoile,
  // une fois la liste rechargée (le projet porte alors l'épingle attendue).
  useEffect(() => {
    if (focusEtoile === null || epingler.isPending) return;
    const projet = donnees?.projets.find((p) => p.id === focusEtoile.id);
    if (projet && projet.starred !== focusEtoile.starred && !epingler.isError) return;
    document.querySelector<HTMLButtonElement>(`[data-etoile="${focusEtoile.id}"]`)?.focus();
    setFocusEtoile(null);
  }, [donnees, focusEtoile, epingler.isPending, epingler.isError]);

  const basculerEpingle = (p: Projet) => {
    if (epingler.isPending) return;
    setFocusEtoile({ id: p.id, starred: !p.starred });
    epingler.mutate(
      { id: p.id, hubId: p.hub_id, epingle: !p.starred },
      {
        onSuccess: () => setAnnonce(p.starred ? `${p.name} désépinglé.` : `${p.name} épinglé.`),
        onError: () => setAnnonce(`Impossible de modifier l'épingle de ${p.name}.`),
      },
    );
  };

  const tousLesDossiers = dossiersRequete.data ?? [];
  const dossiersDuHub = (hubId: number) => tousLesDossiers.filter((f) => f.hub_id === hubId);

  // Ranger (ou sortir : `dossier` null). Le geste est celui de la v1 : tout membre
  // qui voit le projet. Un double envoi pendant l'attente est ignoré.
  const rangerDans = (p: Projet, dossier: DossierLigne | null, depuisPanneau: boolean) => {
    if (ranger.isPending) return;
    if ((p.folder_id ?? null) === (dossier?.id ?? null)) {
      if (depuisPanneau) setRangementOuvert(null);
      return;
    }
    ranger.mutate(
      { projetId: p.id, hubId: p.hub_id, dossierId: dossier?.id ?? null },
      {
        onSuccess: () => {
          setErreurRangement(null);
          setAnnonce(dossier ? `${p.name} rangé dans le dossier ${dossier.name}.` : `${p.name} sorti de son dossier.`);
          setRangementOuvert(null);
          // Le panneau se referme : le focus revient au bouton qui l'a ouvert.
          requestAnimationFrame(() => document.querySelector<HTMLButtonElement>(`[data-rangement="${p.id}"]`)?.focus());
        },
        onError: (e) => {
          const texte =
            e instanceof ApiError && e.status === 404
              ? "Ce dossier ou ce projet n'existe plus : la liste vient d'être relue."
              : "Le rangement n'a pas pu être enregistré. Réessaie.";
          if (depuisPanneau) setErreurRangement({ id: p.id, texte, n: (erreurRangement?.n ?? 0) + 1 });
          else setAnnonce(texte);
        },
      },
    );
  };

  // Avancer ou reculer un dossier dans la rangée de son hub (v1 : glisser les cartes).
  const deplacerDossier = (f: DossierLigne, sens: "avant" | "apres") => {
    if (ordonner.isPending) return;
    const duHub = dossiers.filter((x) => x.hub_id === f.hub_id);
    const i = duHub.findIndex((x) => x.id === f.id);
    const j = sens === "avant" ? i - 1 : i + 1;
    setFocusOrdre({ id: f.id, sens });
    if (j < 0 || j >= duHub.length) {
      setAnnonce(sens === "avant" ? `${f.name} est déjà le premier dossier.` : `${f.name} est déjà le dernier dossier.`);
      return;
    }
    const ids = duHub.map((x) => x.id);
    [ids[i], ids[j]] = [ids[j]!, ids[i]!];
    ordonner.mutate(
      { hubId: f.hub_id, ids },
      {
        onSuccess: () => setAnnonce(`Dossier ${f.name} : position ${j + 1} sur ${duHub.length}.`),
        onError: () => setAnnonce(`Le dossier ${f.name} n'a pas pu être déplacé. Réessaie.`),
      },
    );
  };

  // Le focus suit le dossier déplacé, une fois la rangée relue.
  useEffect(() => {
    if (focusOrdre === null || ordonner.isPending) return;
    document.querySelector<HTMLButtonElement>(`[data-ordre="${focusOrdre.id}-${focusOrdre.sens}"]`)?.focus();
    setFocusOrdre(null);
  }, [dossiersRequete.data, focusOrdre, ordonner.isPending]);

  const choisirVue = (v: VueProjets) => {
    const suivant = new URLSearchParams(params);
    if (v === "miens") suivant.delete("vue");
    else suivant.set("vue", v);
    setParams(suivant, { replace: true });
  };

  const commun: Commun = {
    nomDuHub,
    vue,
    basculerEpingle,
    occupe: epingler.isPending,
    rangement: {
      ouvert: rangementOuvert,
      ouvrir: (id) => {
        setErreurRangement(null);
        setRangementOuvert(id);
      },
      fermer: (id) => {
        setRangementOuvert(null);
        requestAnimationFrame(() => document.querySelector<HTMLButtonElement>(`[data-rangement="${id}"]`)?.focus());
      },
      dossiersDuHub,
      ranger: (p, dossier) => rangerDans(p, dossier, true),
      occupe: ranger.isPending,
      erreur: erreurRangement,
      glisser: setGlisse,
    },
  };

  return (
    <div className="flex max-w-[1280px] flex-col gap-5 pb-10">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Projets
        </h1>
        <div className="flex flex-wrap items-center gap-2">
          {donnees && (
            <button
              ref={declencheurDossier}
              type="button"
              aria-expanded={dossierOuvert}
              aria-controls="nouveau-dossier"
              onClick={() => setDossierOuvert((o) => !o)}
              className={`${boutonCreer} gap-2 border border-encre/14 bg-white text-encre`}
            >
              <span aria-hidden="true">+</span>Nouveau dossier
            </button>
          )}
          <Link to="/projets/nouveau" className={`${boutonCreer} gap-2 bg-vert-action text-white no-underline hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouveau projet
          </Link>
          <GoutteDeTeinte onAnnonce={setAnnonce} />
        </div>
      </header>

      {/* Les trois liens rapides de l'en-tête v1 : l'activité du compte, le calendrier du hub (l'Agenda) et l'annuaire. */}
      <nav aria-label="Raccourcis" data-testid="home-quick-nav" className="-mt-2 flex flex-wrap items-center gap-1">
        <Link to="/activity" className={raccourci}>
          Activité
        </Link>
        <Link to="/agenda" className={raccourci}>
          Calendrier
        </Link>
        <Link to="/projets?vue=tous" className={raccourci}>
          Tous les projets
        </Link>
      </nav>

      {dossierOuvert && donnees && (
        <NouveauDossier
          hubs={donnees.hubs}
          onFini={(dossier) => {
            setAnnonce(`Dossier « ${dossier.name} » créé.`);
            setDossierOuvert(false);
            setFocusDossier(dossier.id);
          }}
          onAnnuler={() => {
            setDossierOuvert(false);
            requestAnimationFrame(() => declencheurDossier.current?.focus());
          }}
        />
      )}

      <p role="status" className="sr-only">
        {annonce || resultat}
      </p>

      <div className="flex flex-wrap items-center gap-3">
        <SegmentedControl<VueProjets>
          label="Projets affichés"
          valeur={vue}
          onChange={choisirVue}
          choix={[
            { valeur: "miens", libelle: "Mes projets" },
            { valeur: "tous", libelle: "Tous les projets" },
          ]}
        />
        <label className="flex min-w-0 flex-1 basis-56 items-center">
          <span className="sr-only">Chercher un projet</span>
          <input
            type="search"
            value={recherche}
            onChange={(e) => (setRecherche(e.target.value), setAnnonce(""))}
            placeholder="Chercher un projet"
            className="min-h-11 w-full rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 focus-visible:outline-2 focus-visible:outline-brand-600"
          />
        </label>
      </div>

      {plusieursHubs && donnees && (
        <div role="group" aria-label="Hubs affichés" className="flex flex-wrap items-center gap-2">
          <span className="text-sm font-bold text-loam-600">Hubs</span>
          {donnees.hubs.map((h) => {
            const allume = !hubsEteints.has(h.id);
            return (
              <button
                key={h.id}
                type="button"
                aria-pressed={allume}
                onClick={() => setHubsEteints((s) => bascule(s, h.id))}
                className={`inline-flex min-h-11 items-center gap-2 rounded-full border px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-brand-600 ${allume ? "border-loam-900/15 bg-white text-loam-800" : "border-dashed border-loam-400 bg-transparent text-loam-600 line-through"}`}
              >
                {h.name}
              </button>
            );
          })}
          {filtre && (
            <span className="text-sm text-loam-700">
              Vue filtrée.{" "}
              <button type="button" className="min-h-11 font-bold underline focus-visible:outline-2 focus-visible:outline-brand-600" onClick={() => setHubsEteints(new Set())}>
                Tout afficher
              </button>
            </span>
          )}
        </div>
      )}

      <PersonnesActives actifs={personnesActives} nomDuHub={nomDuHub} />
      {qgs.map((p) => (
        <BandeauQG key={p.id} projet={p} nomDuHub={nomDuHub} />
      ))}
      <ALire hubs={hubsALire} nomDuHub={nomDuHub} />
      <MisEnAvant projets={enAvant} nomDuHub={nomDuHub} />
      <RecemmentVisites projets={recents} nomDuHub={nomDuHub} />

      {dossiers.length > 0 && (
        <section aria-labelledby="t-dossiers" className="flex flex-col gap-3">
          <h2 id="t-dossiers" className="m-0 text-xl font-black text-brand-800">
            Dossiers
          </h2>
          <ul className="m-0 flex list-none flex-wrap gap-3 p-0" data-testid="home-folders">
            {dossiers.map((f) => {
              const duHub = dossiers.filter((x) => x.hub_id === f.hub_id);
              const rang = duHub.findIndex((x) => x.id === f.id);
              return (
                <li key={`${f.hub_id}-${f.id}`} className="flex flex-col gap-1">
                  <CarteDossier
                    dossier={f}
                    hub={nomDuHub(f.hub_id)}
                    cible={glisse !== null && glisse.hub_id === f.hub_id && glisse.folder_id !== f.id}
                    onDepose={() => {
                      if (glisse) rangerDans(glisse, f, false);
                      setGlisse(null);
                    }}
                  />
                  {duHub.length > 1 && (
                    <div className="flex items-center gap-1">
                      <button
                        type="button"
                        data-ordre={`${f.id}-avant`}
                        aria-label={`Avancer le dossier ${f.name}`}
                        aria-disabled={ordonner.isPending || rang === 0 || undefined}
                        onClick={() => deplacerDossier(f, "avant")}
                        className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg border border-loam-900/15 bg-white text-loam-700 focus-visible:outline-2 focus-visible:outline-brand-600 aria-disabled:opacity-40"
                      >
                        <span aria-hidden="true">←</span>
                      </button>
                      <button
                        type="button"
                        data-ordre={`${f.id}-apres`}
                        aria-label={`Reculer le dossier ${f.name}`}
                        aria-disabled={ordonner.isPending || rang === duHub.length - 1 || undefined}
                        onClick={() => deplacerDossier(f, "apres")}
                        className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg border border-loam-900/15 bg-white text-loam-700 focus-visible:outline-2 focus-visible:outline-brand-600 aria-disabled:opacity-40"
                      >
                        <span aria-hidden="true">→</span>
                      </button>
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
          {glisse && glisse.folder_id !== null && (
            <div
              data-testid="zone-sans-dossier"
              onDragOver={(e) => {
                e.preventDefault();
                e.dataTransfer.dropEffect = "move";
              }}
              onDrop={(e) => {
                e.preventDefault();
                rangerDans(glisse, null, false);
                setGlisse(null);
              }}
              className="rounded-xl border-2 border-dashed border-loam-400 bg-loam-50 px-4 py-3 text-sm font-bold text-loam-700"
            >
              Sans dossier : lâche ici pour sortir {glisse.name} de son dossier.
            </div>
          )}
        </section>
      )}

      {requete.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement des projets…
        </p>
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les projets.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 px-4 text-white`}>
            Réessayer
          </button>
        </div>
      ) : visibles.length === 0 && qgs.length === 0 && enAvant.length === 0 ? (
        <Vide vue={vue} recherche={recherche.trim()} voirTous={() => choisirVue("tous")} />
      ) : (
        <>
          {vue === "tous" ? (
            <GroupesAnnuaire
              projets={visibles.filter((p) => !p.archived)}
              dossiers={(donnees?.dossiers ?? []).filter((f) => !hubsEteints.has(f.hub_id))}
              types={donnees?.types ?? []}
              nomDuHub={nomDuHub}
              commun={commun}
            />
          ) : (
            <>
              {epingles.length > 0 && <Groupe id="t-epingles" titre="Épinglés" projets={epingles} {...commun} />}
              {actifs.length > 0 && <Groupe id="t-projets" titre={epingles.length > 0 ? "Les autres" : "Mes projets"} projets={actifs} {...commun} />}
            </>
          )}
          {archives.length > 0 && (
            <details className="group">
              <summary className="inline-flex min-h-11 cursor-pointer items-center gap-2 font-bold text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600">
                <span aria-hidden="true" className="transition-transform group-open:rotate-90">›</span>
                Projets archivés
              </summary>
              <div className="mt-3">
                <ul className="m-0 mb-2 flex list-none flex-wrap gap-x-4 p-0">
                  {hubsDesArchives.map((h) => (
                    <li key={h.id}>
                      <Link to={`/projets/archives?hub=${h.id}`} className="inline-flex min-h-11 items-center text-sm font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
                        Gérer les projets archivés{plusieursHubs ? ` (${h.name})` : ""}
                      </Link>
                    </li>
                  ))}
                </ul>
                <Grille projets={archives} {...commun} />
              </div>
            </details>
          )}
        </>
      )}

      <DepuisUnModele modeles={modeles} nomDuHub={nomDuHub} />
    </div>
  );
}

// L'annuaire des projets (v1 `projects#directory`, « Tous les projets ») : les projets actifs que je
// lis, rangés par dossier (dans l'ordre posé à la main, hub par hub) puis, pour ceux qui n'ont pas de
// dossier, par type (dans l'ordre des types). Un groupe vide n'existe pas ; le compte est dans son titre.
function GroupesAnnuaire({ projets, dossiers, types, nomDuHub, commun }: { projets: Projet[]; dossiers: { id: number; hub_id: number; name: string; icon: string | null }[]; types: { key: string; label: string }[]; nomDuHub: (id: number) => string | null; commun: Commun }) {
  const groupes: { cle: string; titre: string; icone: string | null; projets: Projet[] }[] = [];
  for (const f of dossiers) {
    const lot = projets.filter((p) => p.hub_id === f.hub_id && p.folder_id === f.id);
    if (lot.length === 0) continue;
    const hub = nomDuHub(f.hub_id);
    groupes.push({ cle: `folder-${f.id}`, titre: hub ? `${f.name} · ${hub}` : f.name, icone: f.icon, projets: lot });
  }
  const rangesIci = new Set(groupes.flatMap((g) => g.projets.map((p) => p.id)));
  const sansDossier = projets.filter((p) => !rangesIci.has(p.id));
  for (const t of types) {
    const lot = sansDossier.filter((p) => p.kind_key === t.key);
    if (lot.length > 0) groupes.push({ cle: `kind-${t.key}`, titre: t.label, icone: null, projets: lot });
  }
  return (
    <>
      {groupes.map((g) => (
        <section key={g.cle} aria-labelledby={`t-${g.cle}`} data-testid="annuaire-groupe" data-group={g.cle} className="flex flex-col gap-3">
          <h2 id={`t-${g.cle}`} className="m-0 flex items-center gap-2 text-xl font-black text-brand-800">
            {g.icone && <span aria-hidden="true">{g.icone}</span>}
            {g.titre}
            <span className="text-sm font-normal text-loam-600">({g.projets.length})</span>
          </h2>
          <Grille projets={g.projets} {...commun} />
        </section>
      ))}
    </>
  );
}

function Vide({ vue, recherche, voirTous }: { vue: VueProjets; recherche: string; voirTous: () => void }) {
  if (recherche) return <p className="m-0 text-loam-700">Aucun projet ne correspond à « {recherche} ».</p>;
  if (vue === "tous") return <p className="m-0 text-loam-700">Aucun projet à afficher.</p>;
  // L'état vide de l'accueil v1 : la phrase chaleureuse du design et son geste (« Nouveau projet »), plus la porte
  // vers « Tous les projets », où l'on voit ce que le hub ouvre à chacun.
  return (
    <div data-testid="home-empty" className="flex flex-col items-start gap-3 rounded-2xl border border-loam-900/10 bg-white p-6">
      <p className="m-0 text-lg font-bold text-loam-900">Tu ne fais encore partie d'aucun projet.</p>
      <p className="m-0 max-w-prose text-loam-700">
        Un projet, c'est là que vit le travail d'un chantier, d'une formation ou d'une saison. Crée le premier et invite ton monde.
      </p>
      <div className="flex flex-wrap items-center gap-3">
        <Link to="/projets/nouveau" className={`${boutonCreer} gap-2 bg-vert-action text-white no-underline hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouveau projet
        </Link>
        <button type="button" onClick={voirTous} className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
          Voir tous les projets
        </button>
      </div>
    </div>
  );
}

// Une carte de la rangée « Dossiers » : la pastille de couleur (l'icône du dossier ou un repère),
// le nom et le nombre de projets que je peux y ouvrir. Elle mène à la page du dossier.
// `cible` : un projet est en train d'être glissé et peut y être rangé.
function CarteDossier({ dossier: f, hub, cible, onDepose }: { dossier: DossierLigne; hub: string | null; cible: boolean; onDepose: () => void }) {
  return (
    <Link
      to={`/projets/dossiers/${f.id}?hub=${f.hub_id}`}
      data-dossier={f.id}
      onDragOver={(e) => {
        if (!cible) return;
        e.preventDefault();
        e.dataTransfer.dropEffect = "move";
      }}
      onDrop={(e) => {
        if (!cible) return;
        e.preventDefault();
        onDepose();
      }}
      className={`flex min-h-11 min-w-[190px] items-center gap-3 rounded-xl border bg-white px-4 py-3 no-underline shadow-sm hover:border-loam-900/25 focus-visible:outline-2 focus-visible:outline-brand-600 ${cible ? "border-dashed border-brand-600" : "border-loam-900/10"}`}
    >
      <span aria-hidden="true" className="flex size-9 flex-none items-center justify-center rounded-lg text-lg text-white" style={{ background: f.color }}>
        {f.icon ?? "▤"}
      </span>
      <span className="min-w-0">
        <span className="block break-words text-sm font-bold text-loam-900 [overflow-wrap:anywhere]">{f.name}</span>
        <span className="block text-xs text-loam-600">
          {f.projets_total} projet{f.projets_total > 1 ? "s" : ""}
          {hub ? ` · ${hub}` : ""}
        </span>
      </span>
    </Link>
  );
}

// « Nouveau dossier » (v1 : un nom et l'icône) : le dossier naît dans un hub à choisir si j'en ai plusieurs.
function NouveauDossier({ hubs, onFini, onAnnuler }: { hubs: { id: number; name: string }[]; onFini: (d: { id: number; name: string }) => void; onAnnuler: () => void }) {
  const creer = useCreerDossier();
  const [hub, setHub] = useState(String(hubs[0]?.id ?? ""));
  const [nom, setNom] = useState("");
  const [icone, setIcone] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const champNom = useRef<HTMLInputElement>(null);
  useEffect(() => champNom.current?.focus(), []);

  const echouer = (texte: string) => {
    setErreur(texte);
    setNErreur((n) => n + 1);
    champNom.current?.focus();
  };

  return (
    <form
      id="nouveau-dossier"
      noValidate
      aria-label="Nouveau dossier"
      onSubmit={(e) => {
        e.preventDefault();
        if (creer.isPending) return;
        const intitule = nom.trim();
        if (!intitule) return echouer("Donne un nom au dossier.");
        setErreur(null);
        creer.mutate(
          { hubId: Number(hub), name: intitule, ...(icone.trim() ? { icon: icone.trim() } : {}) },
          {
            onSuccess: onFini,
            onError: (e) => echouer(e instanceof ApiError && e.status === 422 ? "Le dossier n'a pas pu être créé : vérifie le nom et l'icône." : "Le dossier n'a pas pu être créé. Réessaie."),
          },
        );
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onAnnuler();
        }
      }}
      className="flex max-w-xl flex-col gap-4 rounded-2xl border border-loam-200 bg-white p-4 shadow-sm"
    >
      {hubs.length > 1 && (
        <ListeCherchable
          etiquette="Hub du dossier"
          etiquetteVisible="text-sm font-bold text-loam-800"
          options={hubs.map((h) => ({ valeur: String(h.id), libelle: h.name }))}
          valeur={hub}
          onChoisir={setHub}
        />
      )}
      <div className="flex flex-wrap items-start gap-4">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor="nouveau-dossier-nom" className="text-sm font-bold text-loam-800">
            Nom du dossier
          </label>
          <input
            ref={champNom}
            id="nouveau-dossier-nom"
            type="text"
            value={nom}
            maxLength={200}
            autoComplete="off"
            aria-invalid={erreur ? true : undefined}
            aria-describedby={erreur ? "nouveau-dossier-erreur" : undefined}
            onChange={(e) => setNom(e.target.value)}
            className="min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-base text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600 sm:text-[15px]"
          />
          {erreur && (
            <p key={nErreur} id="nouveau-dossier-erreur" role="alert" className="m-0 text-sm font-bold text-red-700">
              {erreur}
            </p>
          )}
        </div>
        <div className="flex flex-col gap-1">
          <label htmlFor="nouveau-dossier-icone" className="text-sm font-bold text-loam-800">
            Icône du dossier (emoji)
          </label>
          <input
            id="nouveau-dossier-icone"
            type="text"
            value={icone}
            maxLength={8}
            placeholder="🌱"
            autoComplete="off"
            onChange={(e) => setIcone(e.target.value)}
            className="min-h-11 w-28 rounded-lg border border-loam-400 bg-white px-3 text-center text-base text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600 sm:text-[15px]"
          />
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-brand-600 px-4 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {creer.isPending ? "Création…" : "Créer le dossier"}
        </button>
        <button type="button" onClick={onAnnuler} className={`${bouton} border border-loam-900/15 bg-white px-4 text-loam-700`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Le rangement d'un projet dans un dossier : absent sur la page d'un dossier.
export type Rangement = {
  ouvert: number | null;
  ouvrir: (id: number) => void;
  fermer: (id: number) => void;
  dossiersDuHub: (hubId: number) => DossierLigne[];
  ranger: (p: Projet, dossier: DossierLigne | null) => void;
  occupe: boolean;
  erreur: { id: number; texte: string; n: number } | null;
  glisser: (p: Projet | null) => void;
};

export type Commun = {
  nomDuHub: (id: number) => string | null;
  vue: VueProjets;
  basculerEpingle: (p: Projet) => void;
  occupe: boolean;
  rangement?: Rangement;
};

function Groupe({ id, titre, projets, ...commun }: { id: string; titre: string; projets: Projet[] } & Commun) {
  return (
    <section aria-labelledby={id} className="flex flex-col gap-3">
      <h2 id={id} className="m-0 text-xl font-black text-brand-800">
        {titre}
      </h2>
      <Grille projets={projets} {...commun} />
    </section>
  );
}

export function Grille({ projets, ...commun }: { projets: Projet[] } & Commun) {
  return (
    <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 sm:grid-cols-2 xl:grid-cols-3">
      {projets.map((p) => (
        <Carte key={p.id} p={p} {...commun} />
      ))}
    </ul>
  );
}

function Carte({ p, nomDuHub, vue, basculerEpingle, occupe, rangement }: { p: Projet } & Commun) {
  const hub = nomDuHub(p.hub_id);
  const couleur = p.pole?.color ?? "#5b5781";
  // Ranger est le geste de la v1 (porte ouverte à qui voit le projet) : pas sur un
  // archivé, ni en lecture seule, ni sans dossier dans le hub.
  const dossiers = rangement?.dossiersDuHub(p.hub_id) ?? [];
  const rangeable = Boolean(rangement) && !p.archived && !p.read_only && dossiers.length > 0;
  return (
    <li
      draggable={rangeable || undefined}
      onDragStart={rangeable ? (e) => {
        e.dataTransfer.effectAllowed = "move";
        e.dataTransfer.setData("text/plain", String(p.id));
        rangement?.glisser(p);
      } : undefined}
      onDragEnd={rangeable ? () => rangement?.glisser(null) : undefined}
      className="relative flex flex-col overflow-hidden rounded-2xl border border-loam-900/10 bg-white shadow-sm">
      <span aria-hidden="true" className="block h-1.5 w-full" style={{ background: couleur }} />
      <div className="flex flex-1 flex-col gap-3 px-5 pb-4 pt-4">
        <div className="flex items-start gap-3">
          <div className="min-w-0 flex-1">
            <h3 className="m-0 text-base font-bold leading-snug">
              <Link to={`/projets/${p.id}`} className="text-loam-900 no-underline after:absolute after:inset-0 after:rounded-2xl after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600">
                {p.name}
              </Link>
              {p.nouveau && (
                <>
                  <span aria-hidden="true" title="Du nouveau depuis ta dernière visite" className="ml-2 inline-block h-2.5 w-2.5 rounded-full bg-humus-600 align-middle" />
                  <span className="sr-only"> (du nouveau depuis ta dernière visite)</span>
                </>
              )}
            </h3>
            <p className={discret}>{p.pole?.label ?? p.kind}</p>
          </div>
          {p.member && !p.archived && (
            <button
              type="button"
              aria-pressed={p.starred}
              aria-label={p.starred ? `Désépingler ${p.name}` : `Épingler ${p.name}`}
              title={p.starred ? "Désépingler" : "Épingler en tête"}
              aria-disabled={occupe}
              data-etoile={p.id}
              onClick={() => basculerEpingle(p)}
              className="relative z-10 inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl text-loam-600 hover:bg-loam-100 focus-visible:outline-2 focus-visible:outline-brand-600 aria-disabled:cursor-wait"
            >
              <span aria-hidden="true" className={p.starred ? "text-humus-600" : ""}>
                {p.starred ? "★" : "☆"}
              </span>
            </button>
          )}
        </div>

        {p.resume && <p className="m-0 line-clamp-2 text-sm text-loam-700">{p.resume}</p>}

        {rangement && rangeable && (
          <div className="relative z-10 flex flex-col items-start gap-2">
            <button
              type="button"
              data-rangement={p.id}
              aria-expanded={rangement.ouvert === p.id}
              aria-label={`Ranger ${p.name} dans un dossier`}
              onClick={() => (rangement.ouvert === p.id ? rangement.fermer(p.id) : rangement.ouvrir(p.id))}
              className="inline-flex min-h-11 items-center rounded-full border border-loam-900/15 bg-white px-3 text-sm font-bold text-loam-800 focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              Ranger dans…
            </button>
            {rangement.ouvert === p.id && <PanneauRangement p={p} dossiers={dossiers} rangement={rangement} />}
          </div>
        )}

        {(hub || p.read_only || p.archived || (vue === "tous" && (p.member || p.ouvert))) && (
          <p className="m-0 flex flex-wrap gap-2">
            {vue === "tous" && p.member && <span className="rounded-full bg-feuille-500/15 px-2 py-0.5 text-xs font-bold text-feuille-700">Membre</span>}
            {hub && <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">{hub}</span>}
            {vue === "tous" && !p.member && !p.archived && p.ouvert && <span className="rounded-full bg-humus-100 px-2 py-0.5 text-xs font-bold text-humus-700">Ouvert à tous</span>}
            {p.read_only && <span className="rounded-full bg-humus-100 px-2 py-0.5 text-xs font-bold text-humus-700">Lecture seule</span>}
            {p.archived && <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">Archivé</span>}
          </p>
        )}

        <div className="mt-auto flex items-center justify-between gap-3 border-t border-loam-900/10 pt-3">
          <Visages p={p} />
          <span className="flex-none text-xs text-loam-600">A bougé {ilYa(p.derniere_activite)}</span>
        </div>
      </div>
    </li>
  );
}

// « Ranger dans… » : une liste cherchable des dossiers du hub du projet, et
// « Sans dossier » pour l'en sortir. Échap referme et rend le focus au bouton.
function PanneauRangement({ p, dossiers, rangement }: { p: Projet; dossiers: DossierLigne[]; rangement: Rangement }) {
  const options = [{ valeur: "", libelle: "Sans dossier" }, ...dossiers.map((f) => ({ valeur: String(f.id), libelle: f.name }))];
  const idErreur = `rangement-erreur-${p.id}`;
  const champ = `rangement-champ-${p.id}`;
  const erreur = rangement.erreur?.id === p.id ? rangement.erreur : null;
  useEffect(() => document.getElementById(champ)?.focus(), [champ]);
  return (
    <div
      role="group"
      aria-label={`Ranger ${p.name} dans un dossier`}
      onKeyDown={(e) => {
        if (e.key === "Escape" && !e.defaultPrevented) {
          e.preventDefault();
          rangement.fermer(p.id);
        }
      }}
      className="flex w-full flex-col gap-2 rounded-xl border border-loam-200 bg-loam-50 p-3"
    >
      <ListeCherchable
        etiquette="Dossier"
        etiquetteVisible="text-sm font-bold text-loam-800"
        options={options}
        valeur={p.folder_id === null ? "" : String(p.folder_id)}
        inputId={champ}
        invalid={erreur ? true : undefined}
        describedBy={erreur ? idErreur : undefined}
        onChoisir={(v) => {
          if (rangement.occupe) return;
          rangement.ranger(p, v === "" ? null : (dossiers.find((f) => String(f.id) === v) ?? null));
        }}
      />
      {erreur && (
        <p key={erreur.n} id={idErreur} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur.texte}
        </p>
      )}
      <button
        type="button"
        onClick={() => rangement.fermer(p.id)}
        className="inline-flex min-h-11 items-center self-start rounded-lg px-3 text-sm font-bold text-loam-700 underline focus-visible:outline-2 focus-visible:outline-brand-600"
      >
        Fermer
      </button>
    </div>
  );
}

function Visages({ p }: { p: Projet }) {
  if (p.membres_total === 0) return <span className="text-xs text-loam-600">Personne pour l'instant</span>;
  const reste = p.membres_total - p.membres.length;
  const noms = p.membres.map((m) => m.name).join(", ");
  const libelle = reste > 0 ? `${noms} et ${reste} autre${reste > 1 ? "s" : ""}` : noms;
  return (
    <span className="flex flex-none -space-x-1.5" role="img" aria-label={`Membres : ${libelle}`}>
      {p.membres.map((m) => (
        <Avatar key={m.id} name={m.name} size={26} />
      ))}
      {reste > 0 && (
        <span className="inline-flex h-[26px] min-w-[26px] items-center justify-center rounded-full bg-loam-100 px-1 text-xs font-bold text-loam-700 ring-2 ring-white">
          +{reste}
        </span>
      )}
    </span>
  );
}

function bascule<T>(s: Set<T>, v: T): Set<T> {
  const n = new Set(s);
  if (n.has(v)) n.delete(v);
  else n.add(v);
  return n;
}
