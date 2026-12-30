import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { useMe } from "../api/me";
import { usePin, useMyProjects, type Project, type ProjectView } from "../api/myProjects";
import { useCreateFolder, useMyFolders, useFile, type RowFolder } from "../api/projectFolders";
import { itYa } from "../lib/dates";
import { Avatar } from "../ui/Avatar";
import { Icon } from "../ui/Icon";
import { SearchableList } from "../ui/SearchableList";
import { SegmentedControl } from "../ui/Fields";
import { useArrivalAnnouncement } from "./project/arrivalAnnouncement";
import { QGBanner, FromATemplate, FeaturedPut, VisitRecently } from "./project/HomeBanners";
import { Breadcrumb } from "../ui/Navigation";

// La liste des projets v2, d'après la maquette : « Mes projets » par défaut
// (ceux dont je fais partie), « Tous les projets » pour parcourir le reste en
// lecture ; les projets épinglés en tête, le point jaune quand un autre a agi
// depuis ma dernière visite, les archivés repliés en bas. Tous mes hubs
// réunis ; le filtre par hub n'apparaît que si j'en ai plusieurs.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-prune";
// The create gesture keeps the 8 px radius of the design system (DESIGN.md, Button variant="create"), not the pill.
const createButtonClass =
  "inline-flex min-h-11 items-center justify-center rounded-icone px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune";
const subtleClass = "m-0 text-sm text-texte-discret";

const byName = (a: { name: string }, b: { name: string }) => a.name.localeCompare(b.name, "fr");

export function Projects() {
  const [params, setParams] = useSearchParams();
  const view: ProjectView = params.get("view") === "tous" ? "tous" : "miens";
  const query = useMyProjects(view);
  const [hubsOff, setHubsOff] = useState<Set<number>>(new Set());
  const [announcement, setAnnouncement] = useState("");
  const [focusStar, setFocusStar] = useState<{ id: number; starred: boolean } | null>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const pin = usePin();
  const queryFolders = useMyFolders();
  const [openFolder, setOpenFolder] = useState(false);
  const [focusFolder, setFocusFolder] = useState<number | null>(null);
  const folderTrigger = useRef<HTMLButtonElement>(null);
  const file = useFile();
  // La carte dont le panneau « Ranger dans… » est ouvert, et celle qu'on glisse.
  const [openFiling, setOpenFiling] = useState<number | null>(null);
  const [dragged, setDragged] = useState<Project | null>(null);
  const [filingError, setFilingError] = useState<{ id: number; texte: string; n: number } | null>(null);

  const data = query.data;
  // « Nouveau dossier » : montré aux admins, et seulement pour les hubs qu'ils administrent.
  const me = useMe();
  const hubsAdmin = (data?.hubs ?? []).filter((h) => me.data?.hubs.some((m) => m.id === h.id && m.role === "admin"));
  const severalHubs = (data?.hubs.length ?? 0) > 1;
  const hubName = (id: number) => (severalHubs ? (data?.hubs.find((h) => h.id === id)?.name ?? null) : null);

  const visible = useMemo(
    () => (data?.projets ?? []).filter((p) => !hubsOff.has(p.hub_id)),
    [data, hubsOff],
  );

  // Les dossiers de mes hubs, filtrés par les mêmes pastilles de hub que les projets, triés alphabétiquement (fr).
  const folders = useMemo(
    () => (queryFolders.data ?? []).filter((f) => !hubsOff.has(f.hub_id)).slice().sort(byName),
    [queryFolders.data, hubsOff],
  );

  // Un dossier qu'on vient de créer prend le focus, une fois la rangée relue.
  useEffect(() => {
    if (focusFolder === null) return;
    const link = document.querySelector<HTMLAnchorElement>(`[data-folder="${focusFolder}"]`);
    if (!link) return;
    link.focus();
    setFocusFolder(null);
  }, [folders, focusFolder]);

  // Les bandeaux de l'accueil v1 (QG, projets mis en avant, modèles) coiffent « Mes projets » ;
  // ils se taisent dans « Tous les projets » (l'annuaire les range dans ses groupes). Un projet
  // montré en haut ne revient pas dans les listes. Les personnes actives des dernières 24 h
  // vivent sur `/` (Accueil), plus ici.
  const home = data?.accueil;
  const hubOn = <T extends { hub_id: number }>(l: T[] | undefined) => (l ?? []).filter((x) => !hubsOff.has(x.hub_id));
  const banners = view === "miens";
  const qgs = banners ? hubOn(home?.qg) : [];
  const featured = banners ? hubOn(home?.mis_en_avant) : [];
  const onTop = new Set([...qgs, ...featured].map((p) => p.id));
  const templates = view === "miens" ? hubOn(home?.modeles) : [];
  const recent = banners ? hubOn(home?.recents) : [];
  const pinned = visible.filter((p) => p.starred && !p.archived && !onTop.has(p.id));
  const active = visible.filter((p) => !p.starred && !p.archived && !onTop.has(p.id));
  const archives = visible.filter((p) => p.archived);
  // Un lien « Gérer… » par hub qui a des projets archivés : la page lit ?hub=.
  const archiveHubs = (data?.hubs ?? []).filter((h) => archives.some((p) => p.hub_id === h.id));
  const filter = hubsOff.size > 0;
  const account = visible.length === 0 ? "Aucun projet." : `${visible.length} projet${visible.length > 1 ? "s" : ""}.`;
  const result = filter ? `Vue filtrée. ${account}` : "";

  // Une annonce d'épingle cède la place dès que le filtre de hub change.
  useEffect(() => setAnnouncement(""), [result]);

  // « … est à la corbeille. » : l'écran des réglages le laisse ; il est dit à
  // l'arrivée, le focus posé sur le titre.
  useArrivalAnnouncement(Boolean(data), title, setAnnouncement);

  // Après une épingle, la carte change de groupe : on rend le focus à son étoile,
  // une fois la liste rechargée (le projet porte alors l'épingle attendue).
  useEffect(() => {
    if (focusStar === null || pin.isPending) return;
    const project = data?.projets.find((p) => p.id === focusStar.id);
    if (project && project.starred !== focusStar.starred && !pin.isError) return;
    document.querySelector<HTMLButtonElement>(`[data-starred="${focusStar.id}"]`)?.focus();
    setFocusStar(null);
  }, [data, focusStar, pin.isPending, pin.isError]);

  const togglePinned = (p: Project) => {
    if (pin.isPending) return;
    setFocusStar({ id: p.id, starred: !p.starred });
    pin.mutate(
      { id: p.id, hubId: p.hub_id, epingle: !p.starred },
      {
        onSuccess: () => setAnnouncement(p.starred ? `${p.name} désépinglé.` : `${p.name} épinglé.`),
        onError: () => setAnnouncement(`Impossible de modifier l'épingle de ${p.name}.`),
      },
    );
  };

  const allFolders = queryFolders.data ?? [];
  const hubFolders = (hubId: number) => allFolders.filter((f) => f.hub_id === hubId).slice().sort(byName);

  // Ranger (ou sortir : `dossier` null). Le geste est celui de la v1 : tout membre
  // qui voit le projet. Un double envoi pendant l'attente est ignoré.
  const fileIn = (p: Project, folder: RowFolder | null, fromPanel: boolean) => {
    if (file.isPending) return;
    if ((p.folder_id ?? null) === (folder?.id ?? null)) {
      if (fromPanel) setOpenFiling(null);
      return;
    }
    file.mutate(
      { projetId: p.id, hubId: p.hub_id, dossierId: folder?.id ?? null },
      {
        onSuccess: () => {
          setFilingError(null);
          setAnnouncement(folder ? `${p.name} rangé dans le dossier ${folder.name}.` : `${p.name} sorti de son dossier.`);
          setOpenFiling(null);
          // Le panneau se referme : le focus revient au bouton qui l'a ouvert.
          requestAnimationFrame(() => document.querySelector<HTMLButtonElement>(`[data-filing="${p.id}"]`)?.focus());
        },
        onError: (e) => {
          const text =
            e instanceof ApiError && e.status === 404
              ? "Ce dossier ou ce projet n'existe plus : la liste vient d'être relue."
              : "Le rangement n'a pas pu être enregistré. Réessaie.";
          if (fromPanel) setFilingError({ id: p.id, texte: text, n: (filingError?.n ?? 0) + 1 });
          else setAnnouncement(text);
        },
      },
    );
  };

  const chooseView = (v: ProjectView) => {
    const next = new URLSearchParams(params);
    if (v === "miens") next.delete("view");
    else next.set("view", v);
    setParams(next, { replace: true });
  };

  const shared: Shared = {
    hubName,
    vue: view,
    togglePinned,
    busy: pin.isPending,
    filing: {
      ouvert: openFiling,
      ouvrir: (id) => {
        setFilingError(null);
        setOpenFiling(id);
      },
      fermer: (id) => {
        setOpenFiling(null);
        requestAnimationFrame(() => document.querySelector<HTMLButtonElement>(`[data-filing="${id}"]`)?.focus());
      },
      hubFolders,
      file: (p, folder) => fileIn(p, folder, true),
      busy: file.isPending,
      erreur: filingError,
      drag: setDragged,
    },
  };

  return (
    <div className="flex max-w-page flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: "Projets" }]} />
      <header className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Projets
        </h1>
        <div data-page-actions="" className="flex flex-wrap items-center gap-2">
          {hubsAdmin.length > 0 && (
            <button
              ref={folderTrigger}
              type="button"
              aria-expanded={openFolder}
              aria-controls="nouveau-dossier"
              onClick={() => setOpenFolder((o) => !o)}
              className={`${createButtonClass} gap-2 border border-encre/14 bg-white text-encre`}
            >
              <span aria-hidden="true">+</span>Nouveau dossier
            </button>
          )}
          <Link to="/projects/new" className={`${createButtonClass} gap-2 bg-vert-action text-white no-underline hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouveau projet
          </Link>
        </div>
      </header>

      {openFolder && hubsAdmin.length > 0 && (
        <NewFolder
          hubs={hubsAdmin}
          onFinished={(folder) => {
            setAnnouncement(`Dossier « ${folder.name} » créé.`);
            setOpenFolder(false);
            setFocusFolder(folder.id);
          }}
          onCancel={() => {
            setOpenFolder(false);
            requestAnimationFrame(() => folderTrigger.current?.focus());
          }}
        />
      )}

      <p role="status" className="sr-only">
        {announcement || result}
      </p>

      <SegmentedControl<ProjectView>
        label="Projets affichés"
        valeur={view}
        onChange={chooseView}
        choix={[
          { valeur: "miens", libelle: "Mes projets" },
          { valeur: "tous", libelle: "Tous les projets" },
        ]}
      />

      {severalHubs && data && (
        <div role="group" aria-label="Hubs affichés" className="flex flex-wrap items-center gap-2">
          <span className="text-sm font-bold text-texte-discret">Hubs</span>
          {data.hubs.map((h) => {
            const on = !hubsOff.has(h.id);
            return (
              <button
                key={h.id}
                type="button"
                aria-pressed={on}
                onClick={() => setHubsOff((s) => toggle(s, h.id))}
                className={`inline-flex min-h-11 items-center gap-2 rounded-full border px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-prune ${on ? "border-encre/14 bg-white text-encre" : "border-dashed border-filet-champ bg-transparent text-texte-discret line-through"}`}
              >
                {h.name}
              </button>
            );
          })}
          {filter && (
            <span className="text-sm text-encre-douce">
              Vue filtrée.{" "}
              <button type="button" className="min-h-11 font-bold underline focus-visible:outline-2 focus-visible:outline-prune" onClick={() => setHubsOff(new Set())}>
                Tout afficher
              </button>
            </span>
          )}
        </div>
      )}

      {/* Michael, 2026-12-16: the projects are being archived; say it above the HQ band. */}
      <div role="note" className="flex gap-3 rounded-2xl bg-tuile-ble px-4 py-3.5 text-ton-attention" data-testid="projets-archivage">
        <span aria-hidden="true" className="mt-0.5 flex-none">
          <Icon name="projects" size={18} />
        </span>
        <p className="m-0 text-sm leading-normal">
          <span className="font-bold">Les projets sont en cours d'archivage.</span> Ils ne seront plus utilisés.
        </p>
      </div>

      {qgs.map((p) => (
        <QGBanner key={p.id} projet={p} hubName={hubName} />
      ))}
      <FeaturedPut projets={featured} hubName={hubName} />
      <VisitRecently projets={recent} hubName={hubName} />

      {folders.length > 0 && (
        <section aria-labelledby="t-dossiers" className="flex flex-col gap-3">
          <h2 id="t-dossiers" className="m-0 text-xl font-black text-encre">
            Dossiers
          </h2>
          <ul className="m-0 flex list-none flex-wrap gap-3 p-0" data-testid="home-folders">
            {folders.map((f) => (
              <li key={`${f.hub_id}-${f.id}`}>
                <FolderCard
                  dossier={f}
                  hub={hubName(f.hub_id)}
                  cible={dragged !== null && dragged.hub_id === f.hub_id && dragged.folder_id !== f.id}
                  onDropped={() => {
                    if (dragged) fileIn(dragged, f, false);
                    setDragged(null);
                  }}
                />
              </li>
            ))}
          </ul>
          {dragged && dragged.folder_id !== null && (
            <div
              data-testid="zone-sans-dossier"
              onDragOver={(e) => {
                e.preventDefault();
                e.dataTransfer.dropEffect = "move";
              }}
              onDrop={(e) => {
                e.preventDefault();
                fileIn(dragged, null, false);
                setDragged(null);
              }}
              className="rounded-xl border-2 border-dashed border-filet-champ bg-fond-vide px-4 py-3 text-sm font-bold text-encre-douce"
            >
              Sans dossier : lâche ici pour sortir {dragged.name} de son dossier.
            </div>
          )}
        </section>
      )}

      {query.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement des projets…
        </p>
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les projets.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre px-4 text-white`}>
            Réessayer
          </button>
        </div>
      ) : visible.length === 0 && qgs.length === 0 && featured.length === 0 ? (
        <EmptyState vue={view} seeAll={() => chooseView("tous")} />
      ) : (
        <>
          {view === "tous" ? (
            <DirectoryGroups
              projets={visible.filter((p) => !p.archived)}
              dossiers={(data?.dossiers ?? []).filter((f) => !hubsOff.has(f.hub_id))}
              types={data?.types ?? []}
              hubName={hubName}
              shared={shared}
            />
          ) : (
            <>
              {pinned.length > 0 && <Group id="t-epingles" titre="Épinglés" projets={pinned} {...shared} />}
              {active.length > 0 && <Group id="t-projets" titre={pinned.length > 0 ? "Les autres" : "Mes projets"} projets={active} {...shared} />}
            </>
          )}
          {archives.length > 0 && (
            <details className="group">
              <summary className="inline-flex min-h-11 cursor-pointer items-center gap-2 font-bold text-prune focus-visible:outline-2 focus-visible:outline-prune">
                <span aria-hidden="true" className="transition-transform group-open:rotate-90">›</span>
                Projets archivés
              </summary>
              <div className="mt-3">
                <ul className="m-0 mb-2 flex list-none flex-wrap gap-x-4 p-0">
                  {archiveHubs.map((h) => (
                    <li key={h.id}>
                      <Link to={`/projects/archives?hub=${h.id}`} className="inline-flex min-h-11 items-center text-sm font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
                        Gérer les projets archivés{severalHubs ? ` (${h.name})` : ""}
                      </Link>
                    </li>
                  ))}
                </ul>
                <Grid projets={archives} {...shared} />
              </div>
            </details>
          )}
        </>
      )}

      <FromATemplate modeles={templates} hubName={hubName} />
    </div>
  );
}

// L'annuaire des projets (v1 `projects#directory`, « Tous les projets ») : les projets actifs que je
// lis, rangés par dossier (alphabétique fr) puis, pour ceux qui n'ont pas de dossier, par type
// (dans l'ordre des types). Un groupe vide n'existe pas ; le compte est dans son titre.
function DirectoryGroups({ projets: projects, dossiers: folders, types, hubName, shared }: { projets: Project[]; dossiers: { id: number; hub_id: number; name: string; icon: string | null }[]; types: { key: string; label: string }[]; hubName: (id: number) => string | null; shared: Shared }) {
  const groups: { cle: string; titre: string; icon: string | null; projets: Project[] }[] = [];
  for (const f of folders.slice().sort(byName)) {
    const batch = projects.filter((p) => p.hub_id === f.hub_id && p.folder_id === f.id);
    if (batch.length === 0) continue;
    const hub = hubName(f.hub_id);
    groups.push({ cle: `folder-${f.id}`, titre: hub ? `${f.name} · ${hub}` : f.name, icon: f.icon, projets: batch });
  }
  const rangesHere = new Set(groups.flatMap((g) => g.projets.map((p) => p.id)));
  const withoutFolder = projects.filter((p) => !rangesHere.has(p.id));
  for (const t of types) {
    const batch = withoutFolder.filter((p) => p.kind_key === t.key);
    if (batch.length > 0) groups.push({ cle: `kind-${t.key}`, titre: t.label, icon: null, projets: batch });
  }
  return (
    <>
      {groups.map((g) => (
        <section key={g.cle} aria-labelledby={`t-${g.cle}`} data-testid="annuaire-groupe" data-group={g.cle} className="flex flex-col gap-3">
          <h2 id={`t-${g.cle}`} className="m-0 flex items-center gap-2 text-xl font-black text-encre">
            {g.icon && <span aria-hidden="true">{g.icon}</span>}
            {g.titre}
            <span className="text-sm font-normal text-texte-discret">({g.projets.length})</span>
          </h2>
          <Grid projets={g.projets} {...shared} />
        </section>
      ))}
    </>
  );
}

function EmptyState({ vue: view, seeAll }: { vue: ProjectView; seeAll: () => void }) {
  if (view === "tous") return <p className="m-0 text-encre-douce">Aucun projet à afficher.</p>;
  // L'état vide de l'accueil v1 : la phrase chaleureuse du design et son geste (« Nouveau projet »), plus la porte
  // vers « Tous les projets », où l'on voit ce que le hub ouvre à chacun.
  return (
    <div data-testid="home-empty" className="flex flex-col items-start gap-3 rounded-2xl border border-encre/10 bg-white p-6">
      <p className="m-0 text-lg font-bold text-encre">Tu ne fais encore partie d'aucun projet.</p>
      <p className="m-0 max-w-prose text-encre-douce">
        Un projet, c'est là que vit le travail d'un chantier, d'une formation ou d'une saison. Crée le premier et invite ton monde.
      </p>
      <div className="flex flex-wrap items-center gap-3">
        <Link to="/projects/new" className={`${createButtonClass} gap-2 bg-vert-action text-white no-underline hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouveau projet
        </Link>
        <button type="button" onClick={seeAll} className={`${buttonClass} border border-encre/14 bg-white text-prune`}>
          Voir tous les projets
        </button>
      </div>
    </div>
  );
}

// Une carte de la rangée « Dossiers » : la pastille de couleur (l'icône du dossier ou un repère),
// le nom et le nombre de projets que je peux y ouvrir. Elle mène à la page du dossier.
// `cible` : un projet est en train d'être glissé et peut y être rangé.
function FolderCard({ dossier: f, hub, cible: target, onDropped }: { dossier: RowFolder; hub: string | null; cible: boolean; onDropped: () => void }) {
  return (
    <Link
      to={`/projects/folders/${f.id}?hub=${f.hub_id}`}
      data-folder={f.id}
      onDragOver={(e) => {
        if (!target) return;
        e.preventDefault();
        e.dataTransfer.dropEffect = "move";
      }}
      onDrop={(e) => {
        if (!target) return;
        e.preventDefault();
        onDropped();
      }}
      className={`flex min-h-11 min-w-[190px] items-center gap-3 rounded-xl border bg-white px-4 py-3 no-underline shadow-sm hover:border-encre/25 focus-visible:outline-2 focus-visible:outline-prune ${target ? "border-dashed border-prune" : "border-encre/10"}`}
    >
      <span aria-hidden="true" className="flex size-9 flex-none items-center justify-center rounded-lg text-lg text-white" style={{ background: f.color }}>
        {f.icon ?? "▤"}
      </span>
      <span className="min-w-0">
        <span className="block break-words text-sm font-bold text-encre [overflow-wrap:anywhere]">{f.name}</span>
        <span className="block text-xs text-texte-discret">
          {f.projets_total} projet{f.projets_total > 1 ? "s" : ""}
          {hub ? ` · ${hub}` : ""}
        </span>
      </span>
    </Link>
  );
}

// « Nouveau dossier » (v1 : un nom et l'icône) : le dossier naît dans un hub à choisir si j'en ai plusieurs.
function NewFolder({ hubs, onFinished, onCancel }: { hubs: { id: number; name: string }[]; onFinished: (d: { id: number; name: string }) => void; onCancel: () => void }) {
  const create = useCreateFolder();
  const [hub, setHub] = useState(String(hubs[0]?.id ?? ""));
  const [name, setName] = useState("");
  const [icon, setIcon] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const nameField = useRef<HTMLInputElement>(null);
  useEffect(() => nameField.current?.focus(), []);

  const fail = (text: string) => {
    setError(text);
    setNError((n) => n + 1);
    nameField.current?.focus();
  };

  return (
    <form
      id="nouveau-dossier"
      noValidate
      aria-label="Nouveau dossier"
      onSubmit={(e) => {
        e.preventDefault();
        if (create.isPending) return;
        const title = name.trim();
        if (!title) return fail("Donne un nom au dossier.");
        setError(null);
        create.mutate(
          { hubId: Number(hub), name: title, ...(icon.trim() ? { icon: icon.trim() } : {}) },
          {
            onSuccess: onFinished,
            onError: (e) => fail(e instanceof ApiError && e.status === 422 ? "Le dossier n'a pas pu être créé : vérifie le nom et l'icône." : "Le dossier n'a pas pu être créé. Réessaie."),
          },
        );
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onCancel();
        }
      }}
      className="flex max-w-xl flex-col gap-4 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm"
    >
      {hubs.length > 1 && (
        <SearchableList
          etiquette="Hub du dossier"
          visibleLabel="text-sm font-bold text-encre"
          options={hubs.map((h) => ({ valeur: String(h.id), libelle: h.name }))}
          valeur={hub}
          onChoose={setHub}
        />
      )}
      <div className="flex flex-wrap items-start gap-4">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor="nouveau-dossier-nom" className="text-sm font-bold text-encre">
            Nom du dossier
          </label>
          <input
            ref={nameField}
            id="nouveau-dossier-nom"
            type="text"
            value={name}
            maxLength={200}
            autoComplete="off"
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? "nouveau-dossier-erreur" : undefined}
            onChange={(e) => setName(e.target.value)}
            className="min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base text-encre focus-visible:outline-2 focus-visible:outline-prune sm:text-[15px]"
          />
          {error && (
            <p key={nError} id="nouveau-dossier-erreur" role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
        </div>
        <div className="flex flex-col gap-1">
          <label htmlFor="nouveau-dossier-icone" className="text-sm font-bold text-encre">
            Icône du dossier (emoji)
          </label>
          <input
            id="nouveau-dossier-icone"
            type="text"
            value={icon}
            maxLength={8}
            placeholder="🌱"
            autoComplete="off"
            onChange={(e) => setIcon(e.target.value)}
            className="min-h-11 w-28 rounded-lg border border-filet-champ bg-white px-3 text-center text-base text-encre focus-visible:outline-2 focus-visible:outline-prune sm:text-[15px]"
          />
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre px-4 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {create.isPending ? "Création…" : "Créer le dossier"}
        </button>
        <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/14 bg-white px-4 text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Le rangement d'un projet dans un dossier : absent sur la page d'un dossier.
export type Filing = {
  ouvert: number | null;
  ouvrir: (id: number) => void;
  fermer: (id: number) => void;
  hubFolders: (hubId: number) => RowFolder[];
  file: (p: Project, folder: RowFolder | null) => void;
  busy: boolean;
  erreur: { id: number; texte: string; n: number } | null;
  drag: (p: Project | null) => void;
};

export type Shared = {
  hubName: (id: number) => string | null;
  vue: ProjectView;
  togglePinned: (p: Project) => void;
  busy: boolean;
  filing?: Filing;
};

function Group({ id, titre: title, projets: projects, ...shared }: { id: string; titre: string; projets: Project[] } & Shared) {
  return (
    <section aria-labelledby={id} className="flex flex-col gap-3">
      <h2 id={id} className="m-0 text-xl font-black text-encre">
        {title}
      </h2>
      <Grid projets={projects} {...shared} />
    </section>
  );
}

export function Grid({ projets: projects, ...shared }: { projets: Project[] } & Shared) {
  return (
    <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 sm:grid-cols-2 lg:grid-cols-3">
      {projects.map((p) => (
        <Card key={p.id} p={p} {...shared} />
      ))}
    </ul>
  );
}

function Card({ p, hubName, vue: view, togglePinned, busy, filing }: { p: Project } & Shared) {
  const hub = hubName(p.hub_id);
  const color = p.pole?.color ?? "#5b5781";
  // Ranger est le geste de la v1 (porte ouverte à qui voit le projet) : pas sur un
  // archivé, ni en lecture seule, ni sans dossier dans le hub.
  const folders = filing?.hubFolders(p.hub_id) ?? [];
  const filable = Boolean(filing) && !p.archived && !p.read_only && folders.length > 0;
  return (
    <li
      draggable={filable || undefined}
      onDragStart={filable ? (e) => {
        e.dataTransfer.effectAllowed = "move";
        e.dataTransfer.setData("text/plain", String(p.id));
        filing?.drag(p);
      } : undefined}
      onDragEnd={filable ? () => filing?.drag(null) : undefined}
      className="relative flex flex-col overflow-hidden rounded-carte bg-white shadow-carte-douce">
      <div className="flex flex-1 flex-col gap-3 px-5 pb-4 pt-4">
        <div className="flex items-start gap-3">
          <div className="min-w-0 flex-1">
            <h3 className="m-0 text-base font-bold leading-snug">
              <Link to={`/projects/${p.id}`} className="text-encre no-underline after:absolute after:inset-0 after:rounded-carte after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune">
                {p.name}
              </Link>
              {p.nouveau && (
                <>
                  <span aria-hidden="true" title="Du nouveau depuis ta dernière visite" className="ml-2 inline-block h-2.5 w-2.5 rounded-full bg-point-miel ring-[1.5px] ring-encre align-middle" />
                  <span className="sr-only"> (du nouveau depuis ta dernière visite)</span>
                </>
              )}
            </h3>
            <p className={`${subtleClass} flex items-center gap-1.5`}>
              {/* The pôle is a sign (a dot), not a painted band (design system). */}
              <span aria-hidden="true" className="h-2 w-2 flex-none rounded-full" style={{ background: color }} />
              {p.pole?.label ?? p.kind}
            </p>
          </div>
          {p.member && !p.archived && (
            <button
              type="button"
              aria-pressed={p.starred}
              aria-label={p.starred ? `Désépingler ${p.name}` : `Épingler ${p.name}`}
              title={p.starred ? "Désépingler" : "Épingler en tête"}
              aria-disabled={busy}
              data-starred={p.id}
              onClick={() => togglePinned(p)}
              className="relative z-10 inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl text-texte-discret hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:cursor-wait"
            >
              <span aria-hidden="true" className={p.starred ? "text-ton-attention" : ""}>
                {p.starred ? "★" : "☆"}
              </span>
            </button>
          )}
        </div>

        {p.resume && <p className="m-0 line-clamp-2 text-sm text-encre-douce">{p.resume}</p>}

        {filing && filable && (
          <div className="relative z-10 flex flex-col items-start gap-2">
            <button
              type="button"
              data-filing={p.id}
              aria-expanded={filing.ouvert === p.id}
              aria-label={`Ranger ${p.name} dans un dossier`}
              onClick={() => (filing.ouvert === p.id ? filing.fermer(p.id) : filing.ouvrir(p.id))}
              className="inline-flex min-h-11 items-center rounded-full border border-encre/14 bg-white px-3 text-sm font-bold text-encre focus-visible:outline-2 focus-visible:outline-prune"
            >
              Ranger dans…
            </button>
            {filing.ouvert === p.id && <FilingPanel p={p} dossiers={folders} filing={filing} />}
          </div>
        )}

        {(hub || p.read_only || p.archived || (view === "tous" && (p.member || p.ouvert))) && (
          <p className="m-0 flex flex-wrap gap-2">
            {view === "tous" && p.member && <span className="rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-bold text-ton-succes">Membre</span>}
            {hub && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">{hub}</span>}
            {view === "tous" && !p.member && !p.archived && p.ouvert && <span className="rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">Ouvert à tous</span>}
            {p.read_only && <span className="rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">Lecture seule</span>}
            {p.archived && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivé</span>}
          </p>
        )}

        <div className="mt-auto flex items-center justify-between gap-3 border-t border-encre/10 pt-3">
          <Faces p={p} />
          <span className="flex-none text-xs text-texte-discret">A bougé {itYa(p.derniere_activite)}</span>
        </div>
      </div>
    </li>
  );
}

// « Ranger dans… » : une liste cherchable des dossiers du hub du projet, et
// « Sans dossier » pour l'en sortir. Échap referme et rend le focus au bouton.
function FilingPanel({ p, dossiers: folders, filing }: { p: Project; dossiers: RowFolder[]; filing: Filing }) {
  const options = [{ valeur: "", libelle: "Sans dossier" }, ...folders.map((f) => ({ valeur: String(f.id), libelle: f.name }))];
  const errorId = `rangement-erreur-${p.id}`;
  const field = `rangement-champ-${p.id}`;
  const error = filing.erreur?.id === p.id ? filing.erreur : null;
  useEffect(() => document.getElementById(field)?.focus(), [field]);
  return (
    <div
      role="group"
      aria-label={`Ranger ${p.name} dans un dossier`}
      onKeyDown={(e) => {
        if (e.key === "Escape" && !e.defaultPrevented) {
          e.preventDefault();
          filing.fermer(p.id);
        }
      }}
      className="flex w-full flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide p-3"
    >
      <SearchableList
        etiquette="Dossier"
        visibleLabel="text-sm font-bold text-encre"
        options={options}
        valeur={p.folder_id === null ? "" : String(p.folder_id)}
        inputId={field}
        invalid={error ? true : undefined}
        describedBy={error ? errorId : undefined}
        onChoose={(v) => {
          if (filing.busy) return;
          filing.file(p, v === "" ? null : (folders.find((f) => String(f.id) === v) ?? null));
        }}
      />
      {error && (
        <p key={error.n} id={errorId} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error.texte}
        </p>
      )}
      <button
        type="button"
        onClick={() => filing.fermer(p.id)}
        className="inline-flex min-h-11 items-center self-start rounded-lg px-3 text-sm font-bold text-encre-douce underline focus-visible:outline-2 focus-visible:outline-prune"
      >
        Fermer
      </button>
    </div>
  );
}

function Faces({ p }: { p: Project }) {
  if (p.membres_total === 0) return <span className="text-xs text-texte-discret">Personne pour l'instant</span>;
  const remainder = p.membres_total - p.membres.length;
  const names = p.membres.map((m) => m.name).join(", ");
  const label = remainder > 0 ? `${names} et ${remainder} autre${remainder > 1 ? "s" : ""}` : names;
  return (
    <span className="flex flex-none -space-x-1.5" role="img" aria-label={`Membres : ${label}`}>
      {p.membres.map((m) => (
        <Avatar key={m.id} name={m.name} size={26} />
      ))}
      {remainder > 0 && (
        <span className="inline-flex h-[26px] min-w-[26px] items-center justify-center rounded-full bg-tuile-lavande px-1 text-xs font-bold text-encre-douce ring-2 ring-white">
          +{remainder}
        </span>
      )}
    </span>
  );
}

function toggle<T>(s: Set<T>, v: T): Set<T> {
  const n = new Set(s);
  if (n.has(v)) n.delete(v);
  else n.add(v);
  return n;
}
