import { FormEvent, useEffect, useMemo, useRef, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { tailleLisible } from "../../api/envoiDirect";
import { useMe } from "../../api/me";
import { TAILLE_MAX_FICHIER_PROJET } from "../../api/projectUpload";
import {
  useBibliotheque,
  useCreerDocument,
  useCreerDossier,
  useCreerLien,
  useDeposerFichiersBibliotheque,
  useDossiersOuRanger,
  useArchiverSelection,
  useDeplacerElements,
  useJeterElements,
  useRenommerElement,
  useRechercheBibliotheque,
  type DossierBibliotheque,
  type ItemBibliotheque,
} from "../../api/bibliotheque";
import { Button } from "../../ui/Button";
import { SearchInput, SegmentedControl } from "../../ui/Champs";
import { Icon } from "../../ui/Icon";
import { PageHeader } from "../../ui/PageHeader";
import { Skeleton } from "../../ui/Retours";
import { AccesDuDossier } from "./AccesDuDossier";
import { ArbreBibliotheque } from "./ArbreBibliotheque";
import { BandeauAnnonce, useAnnonceRecue } from "./annonceRecue";
import { useFileDrop } from "./fileDrop";
import { api } from "../../api/client";
import {
  BarreSelection,
  CaseDeChoix,
  MenuElement,
  PanneauDeplacer,
  PanneauRenommer,
  raisonDuRefus,
  TYPE_GLISSE,
  useGlisserVersDossier,
  type Geste,
} from "./GestesBibliotheque";

const fileCount = (n: number) => (n === 1 ? "1 fichier" : `${n} fichiers`);
const failureReason = (code: string) =>
  code === "too_large"
    ? `plus de ${tailleLisible(TAILLE_MAX_FICHIER_PROJET)}`
    : code === "directory"
      ? "un dossier ne s'envoie pas, dépose ses fichiers"
      : code === "bibliotheque_forbidden"
        ? "tu n'as pas accès à ce dossier"
        : "envoi interrompu, réessaie";

type Tri = "nom" | "recents" | "taille";
const TRIS: { valeur: Tri; libelle: string }[] = [
  { valeur: "nom", libelle: "Nom" },
  { valeur: "recents", libelle: "Récents" },
  { valeur: "taille", libelle: "Taille" },
];

export function Bibliotheque() {
  const { dossierId } = useParams();
  const { data, isLoading, error } = useBibliotheque(dossierId);

  if (isLoading) {
    return (
      <div className="max-w-page">
        <Skeleton label="Chargement de la Bibliothèque" lignes={6} />
      </div>
    );
  }
  if (error || !data) {
    const code = error instanceof ApiError ? error.code : "unknown";
    return (
      <p className="m-0 text-encre">
        {code === "bibliotheque_forbidden"
          ? "La Bibliothèque est réservée aux membres actifs du collectif."
          : "Ce dossier est introuvable."}
      </p>
    );
  }
  return <PageDossier key={data.id} data={data} />;
}

function PageDossier({ data }: { data: DossierBibliotheque }) {
  const navigate = useNavigate();
  const { data: me } = useMe();
  const qc = useQueryClient();
  const creerDossier = useCreerDossier();
  const creerDocument = useCreerDocument();
  const creerLien = useCreerLien();
  const deposer = useDeposerFichiersBibliotheque();
  const fichierRef = useRef<HTMLInputElement>(null);
  const [menuNouveau, setMenuNouveau] = useState(false);
  const [menu, setMenu] = useState<"dossier" | "document" | "lien" | null>(null);
  const [titre, setTitre] = useState("");
  const [url, setUrl] = useState("");
  const [refus, setRefus] = useState<string | null>(null);
  const [nouveaux, setNouveaux] = useState<Set<number>>(new Set());
  const [params, setParams] = useSearchParams();
  const tri: Tri = TRIS.some((t) => t.valeur === params.get("tri")) ? (params.get("tri") as Tri) : "nom";
  const [terme, setTerme] = useState("");
  const [termeDiffere, setTermeDiffere] = useState("");
  const annonce = useAnnonceRecue();
  const [progress, setProgress] = useState(0);
  const [sending, setSending] = useState("");
  const [sent, setSent] = useState("");
  const [failure, setFailure] = useState<string | null>(null);

  const hubId = me?.current_hub?.id ?? null;
  const { data: arbre } = useDossiersOuRanger();
  const folderName = (id: number) =>
    id === data.id ? data.title : (data.items.find((i) => i.id === id)?.title ?? arbre?.find((d) => d.id === id)?.title ?? "ce dossier");

  // Les fichiers arrivent par « Envoyer des fichiers » ou glissés depuis l'ordinateur :
  // dans le dossier ouvert, ou dans celui dont on survole la rangée.
  const sendFiles = (parentId: number, files: File[], directories: string[] = []) => {
    if (hubId === null || (files.length === 0 && directories.length === 0)) return;
    if (deposer.isPending) {
      setFailure("Un envoi est déjà en cours. Attends qu'il se termine pour en déposer d'autres.");
      return;
    }
    const refused = directories.map((nom) => ({ nom, code: "directory" }));
    const report = (failures: { nom: string; code: string }[]) =>
      setFailure(failures.length === 0 ? null : `Pas envoyé : ${failures.map((f) => `${f.nom} (${failureReason(f.code)})`).join(", ")}.`);
    setSent("");
    report(refused);
    if (files.length === 0) return;
    const name = folderName(parentId);
    setProgress(0);
    setSending(`Envoi de ${fileCount(files.length)} dans « ${name} »…`);
    deposer.mutate(
      { parentId, hubId, fichiers: files, progres: setProgress },
      {
        onSuccess: (r) => {
          if (r.poses.length > 0) setSent(`${fileCount(r.poses.length)} ${r.poses.length === 1 ? "ajouté" : "ajoutés"} dans « ${name} ».`);
          if (parentId === data.id) setNouveaux(new Set(r.poses.map((p) => p.id)));
          report([...refused, ...r.echecs]);
        },
        onError: () => setFailure("Les fichiers n'ont pas pu être envoyés. Réessaie."),
      },
    );
  };

  const dropTarget = useFileDrop(data.writable && hubId !== null, (target, { files, directories }) => {
    sendFiles(target.folderId ?? data.id, files, directories);
  });

  useEffect(() => {
    const t = setTimeout(() => setTermeDiffere(terme), 250);
    return () => clearTimeout(t);
  }, [terme]);
  const enRecherche = termeDiffere.trim().length >= 2;
  const recherche = useRechercheBibliotheque(termeDiffere, data.root ? undefined : data.id);

  const changerTri = (t: Tri) => {
    const suite = new URLSearchParams(params);
    if (t === "nom") suite.delete("tri");
    else suite.set("tri", t);
    setParams(suite, { replace: true });
  };

  const dossiers = useMemo(() => trier(data.items.filter((i) => i.type === "vault"), tri), [data.items, tri]);
  const fichiers = useMemo(() => trier(data.items.filter((i) => i.type !== "vault"), tri), [data.items, tri]);
  const resultats = useMemo(() => trier(recherche.data ?? [], tri), [recherche.data, tri]);

  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    setRefus(null);
    const parent_id = data.id;
    const fin = () => {
      setMenu(null);
      setTitre("");
      setUrl("");
    };
    const echec = (err: unknown) => setRefus(err instanceof ApiError ? err.code : "Erreur");
    if (menu === "dossier") {
      creerDossier.mutate({ title: titre, parent_id }, { onSuccess: fin, onError: echec });
    } else if (menu === "document") {
      creerDocument.mutate(
        { parent_id, title: titre, body: "<p></p>" },
        {
          onSuccess: (r) => {
            fin();
            navigate(`/bibliotheque/documents/${r.document.id}`);
          },
          onError: echec,
        },
      );
    } else if (menu === "lien") {
      creerLien.mutate({ parent_id, url, title: titre || undefined }, { onSuccess: fin, onError: echec });
    }
  };

  const ouvrir = (quoi: "dossier" | "document" | "lien") => {
    setMenuNouveau(false);
    setPanneau(null);
    setMenu(quoi);
  };

  // ── Les gestes : sélection, menu ⋯, renommer, déplacer, corbeille, zip ──
  const renommer = useRenommerElement();
  const deplacer = useDeplacerElements();
  const jeter = useJeterElements();
  const archiver = useArchiverSelection();
  const [choisis, setChoisis] = useState<Set<number>>(new Set());
  const [panneau, setPanneau] = useState<
    { quoi: "renommer"; item: { id: number; title: string; type?: string } } | { quoi: "deplacer"; ids: number[]; nom: string } | null
  >(null);
  const [erreurGeste, setErreurGeste] = useState<string | null>(null);
  const [avis, setAvis] = useState<{ texte: string; rendre?: number[] } | null>(null);
  const occupe = renommer.isPending || deplacer.isPending || jeter.isPending || archiver.isPending;

  const basculer = (id: number) =>
    setChoisis((avant) => {
      const suite = new Set(avant);
      if (suite.has(id)) suite.delete(id);
      else suite.add(id);
      return suite;
    });
  const nomDe = (ids: number[]) =>
    ids.length === 1 ? `« ${data.items.find((i) => i.id === ids[0])?.title ?? "cet élément"} »` : `${ids.length} éléments`;

  const ouvrirPanneau = (p: NonNullable<typeof panneau>) => {
    setMenu(null);
    setErreurGeste(null);
    setPanneau(p);
  };

  const deplacerVers = (ids: number[], dossierId: number) => {
    setErreurGeste(null);
    deplacer.mutate(
      { ids, folderId: dossierId },
      {
        onSuccess: (r) => {
          setPanneau(null);
          setChoisis(new Set());
          const nb = r.moved.length;
          const refus = r.failures.filter((f) => f.code !== "already_there").length;
          setAvis({
            texte:
              (nb ? `${nb === 1 ? "1 élément déplacé" : `${nb} éléments déplacés`} dans « ${r.folder.title} ».` : "Rien n'a été déplacé.") +
              (refus ? ` ${refus} n'${refus > 1 ? "ont" : "a"} pas pu l'être (un dossier ne va pas dans lui-même).` : ""),
          });
        },
        onError: (e) => setErreurGeste(raisonDuRefus(e)),
      },
    );
  };

  const jeterIds = (ids: number[]) => {
    jeter.mutate(ids, {
      onSuccess: (r) => {
        setChoisis(new Set());
        setAvis(
          r.trashed.length
            ? { texte: `${nomDe(r.trashed)} mis à la corbeille.`, rendre: r.trashed }
            : { texte: "Rien n'a été mis à la corbeille." },
        );
      },
      onError: (e) => setAvis({ texte: raisonDuRefus(e) }),
    });
  };

  const rendre = async (ids: number[]) => {
    await api("/my/library/restore", { method: "POST", body: { ids } });
    setAvis({ texte: ids.length > 1 ? "Les éléments sont revenus." : "L'élément est revenu." });
    await qc.invalidateQueries({ queryKey: [ "bibliotheque" ] });
  };

  const telechargerSelection = (ids: number[]) => {
    archiver.mutate(
      { folderId: data.id, ids },
      {
        onSuccess: (r) => {
          setChoisis(new Set());
          setAvis({ texte: `Archive de ${r.count === 1 ? "1 élément" : `${r.count} éléments`} en préparation. Le lien apparaît ici dès qu'elle est prête.` });
        },
        onError: (e) => setAvis({ texte: raisonDuRefus(e) }),
      },
    );
  };

  const geste = (g: Geste, item: ItemBibliotheque) => {
    if (g === "renommer") ouvrirPanneau({ quoi: "renommer", item });
    else if (g === "deplacer") ouvrirPanneau({ quoi: "deplacer", ids: [ item.id ], nom: `« ${item.title} »` });
    else if (g === "corbeille") jeterIds([ item.id ]);
    else if (g === "lien") {
      const adresse = `${window.location.origin}/app${lienDe(item)}`;
      void navigator.clipboard?.writeText(adresse).then(
        () => setAvis({ texte: `Lien de « ${item.title} » copié.` }),
        () => setAvis({ texte: `Lien : ${adresse}` }),
      );
    }
  };

  const glisses = useRef<number[]>([]);
  // Glisser des éléments sur un dossier de l'arbre ou de la liste : jamais sur lui-même, ni sur le dossier ouvert.
  const glisseVers = useGlisserVersDossier(
    data.writable,
    (id) => id === data.id || glisses.current.includes(id),
    (dossierId, ids) => deplacerVers(ids, dossierId),
  );
  const commencerGlisse = (item: ItemBibliotheque) => (e: React.DragEvent) => {
    const ids = choisis.has(item.id) ? [ ...choisis ] : [ item.id ];
    glisses.current = ids;
    e.dataTransfer.setData(TYPE_GLISSE, JSON.stringify(ids));
    e.dataTransfer.effectAllowed = "move";
  };
  const cible = dropTarget?.folderId ?? glisseVers;
  const visibles = [ ...dossiers, ...fichiers ];
  const toutChoisi = visibles.length > 0 && visibles.every((i) => choisis.has(i.id));

  return (
    <div className="max-w-page pb-10">
      <div className="mb-sections">
        <PageHeader
          title={
            !data.root && data.writable ? (
              <span className="inline-flex items-center gap-2">
                {data.title}
                <button
                  type="button"
                  aria-label={`Renommer le dossier ${data.title}`}
                  onClick={() => ouvrirPanneau({ quoi: "renommer", item: { id: data.id, title: data.title, type: "vault" } })}
                  className="inline-flex h-10 w-10 items-center justify-center rounded-full text-texte-discret hover:bg-canevas hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
                >
                  <Icon name="crayon" size={20} />
                </button>
              </span>
            ) : (
              data.title
            )
          }
          // À la racine, le fil ne dirait que le titre de la page.
          breadcrumb={data.root ? [] : data.breadcrumb.map((m, i) => ({ libelle: m.title, to: i === 0 ? "/bibliotheque" : `/bibliotheque/dossiers/${m.id}` }))}
          meta={resume(data.items)}
          actions={
            data.writable && (
              <>
                <Button variant="primary" onClick={() => fichierRef.current?.click()} disabled={deposer.isPending} icone={<Icon name="envoyer" size={15} />}>
                  {deposer.isPending ? "Envoi…" : "Envoyer des fichiers"}
                </Button>
                {/* Création à droite, au format des « + Nouveau » (Michael, 2026-12-16). */}
                <span className="relative">
                  <Button variant="create" aria-expanded={menuNouveau} aria-haspopup="menu" onClick={() => setMenuNouveau((v) => !v)}>
                    Nouveau
                  </Button>
                  {menuNouveau && (
                    <span role="menu" className="absolute right-0 top-11 z-20 block w-60 rounded-2xl border border-encre/10 bg-white p-1.5 shadow-lg">
                      <ElementDeMenu onClick={() => ouvrir("dossier")} icone="dossier">Nouveau dossier</ElementDeMenu>
                      <ElementDeMenu onClick={() => ouvrir("document")} icone="notes">Nouveau document</ElementDeMenu>
                      <ElementDeMenu onClick={() => ouvrir("lien")} icone="lien">Lien Google Drive</ElementDeMenu>
                    </span>
                  )}
                </span>
                <input
                  ref={fichierRef}
                  type="file"
                  className="sr-only"
                  multiple
                  aria-label="Fichiers à envoyer"
                  onChange={(e) => {
                    sendFiles(data.id, Array.from(e.target.files ?? []));
                    e.target.value = "";
                  }}
                />
              </>
            )
          }
        />
      </div>

      <BandeauAnnonce texte={annonce} />

      <div className="flex flex-col gap-6 md:flex-row md:items-start">
        <ArbreBibliotheque courantId={data.id} cible={cible} />

        <section className="min-w-0 flex-1">
          {!data.root && <AccesDuDossier key={data.id} dossier={data} />}
          <p role="status" className={deposer.isPending || sent ? "m-0 mb-4 text-sm font-semibold text-encre" : "sr-only"}>
            {deposer.isPending ? sending : sent}
          </p>
          {deposer.isPending && <progress aria-label="Envoi des fichiers" max={1} value={progress} className="mb-4 block h-2 w-full max-w-sm" />}
          {failure && (
            <p role="alert" className="m-0 mb-4 text-sm font-bold text-alerte [overflow-wrap:anywhere]">
              {failure}
            </p>
          )}
          {dropTarget && (
            <>
              {dropTarget.folderId === null && (
                <div aria-hidden="true" className="pointer-events-none fixed inset-2 z-30 rounded-2xl border-2 border-dashed border-prune md:left-[88px]" />
              )}
              <p aria-hidden="true" className="pointer-events-none fixed bottom-24 left-1/2 z-40 m-0 max-w-[90vw] -translate-x-1/2 truncate rounded-full bg-encre px-5 py-3 text-sm font-bold text-white shadow-lg">
                Dépose pour envoyer dans « {folderName(dropTarget.folderId ?? data.id)} »
              </p>
            </>
          )}

          {menu && (
            <form onSubmit={soumettre} className="mb-6 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm">
              <p className="m-0 mb-3 font-bold text-encre">
                {menu === "dossier" ? "Nouveau dossier" : menu === "document" ? "Nouveau document" : "Lien Google Drive"}
              </p>
              <label className="mb-3 block text-sm font-medium text-encre">
                Titre
                <input className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2" value={titre} onChange={(e) => setTitre(e.target.value)} required={menu !== "lien"} autoFocus />
              </label>
              {menu === "lien" && (
                <label className="mb-3 block text-sm font-medium text-encre">
                  Adresse
                  <input className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2" value={url} onChange={(e) => setUrl(e.target.value)} required type="url" placeholder="https://drive.google.com/…" />
                </label>
              )}
              <div className="flex gap-2">
                <Button type="submit" variant="primary">
                  Créer
                </Button>
                <Button onClick={() => setMenu(null)}>Annuler</Button>
              </div>
            </form>
          )}
          {refus && (
            <p role="alert" className="mb-4 rounded-xl bg-white px-4 py-3 text-sm text-rouge">
              {refus}
            </p>
          )}
          {panneau?.quoi === "renommer" && (
            <PanneauRenommer
              key={panneau.item.id}
              item={panneau.item}
              envoi={renommer.isPending}
              erreur={erreurGeste}
              onAnnuler={() => setPanneau(null)}
              onValider={(t) =>
                renommer.mutate(
                  { id: panneau.item.id, title: t },
                  { onSuccess: () => (setPanneau(null), setAvis({ texte: `Renommé en « ${t} ».` })), onError: (e) => setErreurGeste(raisonDuRefus(e)) },
                )
              }
            />
          )}
          {panneau?.quoi === "deplacer" && (
            <PanneauDeplacer
              nom={panneau.nom}
              ids={panneau.ids}
              dossierCourant={data.id}
              envoi={deplacer.isPending}
              erreur={erreurGeste}
              onAnnuler={() => setPanneau(null)}
              onValider={(id) => deplacerVers(panneau.ids, id)}
            />
          )}
          {avis && (
            <p role="status" className="mb-4 flex flex-wrap items-center gap-3 rounded-xl bg-tuile-lavande px-4 py-3 text-sm font-semibold text-encre">
              <span>{avis.texte}</span>
              {avis.rendre && avis.rendre.length > 0 && (
                <button type="button" onClick={() => void rendre(avis.rendre!)} className="font-bold text-prune underline underline-offset-2">
                  Annuler
                </button>
              )}
              <button type="button" aria-label="Fermer ce message" onClick={() => setAvis(null)} className="ml-auto text-texte-discret hover:text-encre">
                <Icon name="fermer" size={16} />
              </button>
            </p>
          )}
          {data.archive?.state === "preparing" && <p className="mb-4 text-sm font-semibold text-texte-discret">Archive en préparation…</p>}
          {data.archive?.state === "ready" && (
            <p className="mb-4 flex flex-wrap items-center gap-3 rounded-xl border border-encre/10 bg-white px-4 py-3 text-sm text-encre">
              <Icon name="telecharger" size={17} />
              <span>
                Archive prête : <strong>{data.archive.filename}</strong> ({tailleLisible(data.archive.byte_size)}, {quandLisible(data.archive.created_at)})
              </span>
              <a href={data.archive.url} className="font-bold text-prune underline underline-offset-2">
                Télécharger l'archive
              </a>
            </p>
          )}

          <div className="mb-6 flex flex-wrap items-center gap-3" data-help="library-search">
            <SearchInput
              label="Chercher un élément par son nom"
              placeholder={data.root ? "Chercher dans toute la Bibliothèque…" : "Chercher dans ce dossier et ses sous-dossiers…"}
              value={terme}
              onChange={(e) => setTerme(e.target.value)}
              className="min-w-0 flex-[1_1_20rem]"
            />
            <SegmentedControl label="Trier" valeur={tri} onChange={changerTri} choix={TRIS} />
          </div>

          {enRecherche ? (
            <Resultats terme={termeDiffere.trim()} items={resultats} chargement={recherche.isLoading} />
          ) : data.items.length === 0 ? (
            <ZoneDeDepot ecriture={data.writable} survol={dropTarget?.folderId === null} onChoisir={() => fichierRef.current?.click()} onCreer={ouvrir} />
          ) : (
            <>
              {choisis.size > 0 && !enRecherche && (
                <BarreSelection
                  nombre={choisis.size}
                  occupe={occupe}
                  onDeplacer={() => ouvrirPanneau({ quoi: "deplacer", ids: [ ...choisis ], nom: nomDe([ ...choisis ]) })}
                  onTelecharger={() => telechargerSelection([ ...choisis ])}
                  onJeter={() => jeterIds([ ...choisis ])}
                  onVider={() => setChoisis(new Set())}
                />
              )}
              {dossiers.length > 0 && (
                <>
                  <h2 className="m-0 mb-3 text-secondaire font-black uppercase tracking-widest text-texte-discret">Dossiers</h2>
                  <ul className={`${LISTE} mb-8`} data-help="library-folders">
                    {dossiers.map((d) => (
                      <li
                        key={d.id}
                        data-drop-folder={d.id}
                        className={`${RANGEE} ${cible === d.id ? "relative z-10 outline-2 outline-prune" : ""}`}
                      >
                        <LigneDossier
                          item={d}
                          gestes={data.writable ? { choisi: choisis.has(d.id), onBasculer: basculer, onGeste: geste, onGlisser: commencerGlisse(d) } : undefined}
                        />
                      </li>
                    ))}
                  </ul>
                </>
              )}
              {fichiers.length > 0 && (
                <>
                  <div className="mb-3 flex items-center justify-between gap-3">
                    <h2 className="m-0 text-secondaire font-black uppercase tracking-widest text-texte-discret">Fichiers</h2>
                    {data.writable && (
                      <label className="flex cursor-pointer items-center gap-2 text-sm font-bold text-encre">
                        <input
                          type="checkbox"
                          className="h-5 w-5 accent-prune"
                          checked={toutChoisi}
                          onChange={() => setChoisis(toutChoisi ? new Set() : new Set(visibles.map((i) => i.id)))}
                        />
                        Tout choisir
                      </label>
                    )}
                  </div>
                  <ul className={LISTE} data-help="library-files">
                    {fichiers.map((f) => (
                      <li key={f.id} className={RANGEE}>
                        <LigneFichier
                          item={f}
                          nouveau={nouveaux.has(f.id)}
                          gestes={data.writable ? { choisi: choisis.has(f.id), onBasculer: basculer, onGeste: geste, onGlisser: commencerGlisse(f) } : undefined}
                        />
                      </li>
                    ))}
                  </ul>
                </>
              )}
            </>
          )}
        </section>
      </div>
    </div>
  );
}

function ElementDeMenu({ onClick, icone, children }: { onClick: () => void; icone: "dossier" | "notes" | "lien"; children: string }) {
  return (
    <button
      type="button"
      role="menuitem"
      onClick={onClick}
      className="flex min-h-10 w-full items-center gap-2.5 rounded-xl px-3 text-left text-[15px] text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
    >
      <Icon name={icone} size={17} />
      {children}
    </button>
  );
}

type GestesLigne = { choisi: boolean; onBasculer: (id: number) => void; onGeste: (g: Geste, item: ItemBibliotheque) => void; onGlisser: (e: React.DragEvent) => void };

// Dossiers et fichiers partagent la même liste. Pas d'overflow-hidden : il
// couperait le menu « ··· » des dernières rangées ; ce sont elles qui s'arrondissent.
const LISTE = "m-0 list-none rounded-2xl border border-encre/10 bg-white p-0";
const RANGEE = "border-t border-encre/10 first:rounded-t-2xl first:border-t-0 last:rounded-b-2xl *:rounded-[inherit]";

function LigneDossier({ item, gestes }: { item: ItemBibliotheque; gestes?: GestesLigne }) {
  return (
    <div
      draggable={!!gestes}
      onDragStart={gestes?.onGlisser}
      className={`flex items-center gap-3 px-4 py-2 transition-colors ${gestes?.choisi ? "bg-tuile-lavande" : "hover:bg-canevas/60"}`}
    >
      {gestes && <CaseDeChoix item={item} choisi={gestes.choisi} onBasculer={gestes.onBasculer} />}
      <Link
        to={`/bibliotheque/dossiers/${item.id}`}
        draggable={false}
        className="group flex min-h-11 min-w-0 flex-1 items-center gap-3 text-encre no-underline focus-visible:outline-2 focus-visible:outline-prune"
      >
        {/* Même largeur que la pastille d'un fichier : les titres des deux listes s'alignent. */}
        <span className="flex w-11 shrink-0 justify-center">
          <DossierJaune />
        </span>
        <span className="flex min-w-0 flex-1 flex-col sm:flex-row sm:items-center sm:gap-4">
          <span className="flex min-w-0 items-center gap-1.5 font-bold sm:flex-1">
            <span className="truncate group-hover:underline">{item.title}</span>
            {item.restricted && (
              <span className="shrink-0 text-texte-discret">
                <Icon name="cadenas" size={14} label="Accès restreint" />
              </span>
            )}
          </span>
          <span className="shrink-0 text-sm text-texte-discret">{contenu(item.contents)}</span>
        </span>
      </Link>
      {gestes && <MenuElement item={item} onGeste={gestes.onGeste} />}
    </div>
  );
}

export function DossierJaune() {
  return (
    <svg width="34" height="34" viewBox="0 0 24 24" aria-hidden className="shrink-0">
      <path d="M3 6.5A1.5 1.5 0 0 1 4.5 5H9l2 2h8.5A1.5 1.5 0 0 1 21 8.5v9a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5z" fill="var(--color-point-miel)" stroke="var(--color-data-depenses)" strokeWidth="1.2" strokeLinejoin="round" />
    </svg>
  );
}

const lienDe = (item: ItemBibliotheque) =>
  item.type === "vault"
    ? `/bibliotheque/dossiers/${item.id}`
    : item.type === "document"
      ? `/bibliotheque/documents/${item.id}`
      : item.type === "upload"
        ? `/bibliotheque/fichiers/${item.id}`
        : `/bibliotheque/liens/${item.id}`;

function LigneFichier({
  item,
  nouveau = false,
  avecDossier = false,
  gestes,
}: {
  item: ItemBibliotheque;
  nouveau?: boolean;
  avecDossier?: boolean;
  gestes?: GestesLigne;
}) {
  const octets = item.file?.byte_size;
  const telecharger = item.type === "upload" ? item.file?.download_url : null;
  return (
    <div
      draggable={!!gestes}
      onDragStart={gestes?.onGlisser}
      className={`flex items-center gap-3 px-4 py-3 ${gestes?.choisi ? "bg-tuile-lavande" : nouveau ? "bg-carte-journee" : ""}`}
    >
      {gestes && <CaseDeChoix item={item} choisi={gestes.choisi} onBasculer={gestes.onBasculer} />}
      {item.type === "vault" ? <DossierJaune /> : <Pastille item={item} />}
      <Link to={lienDe(item)} draggable={false} className="min-w-0 flex-1 text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
        <span className="block truncate font-bold">{item.title}</span>
        <span className="block truncate text-sm text-texte-discret">
          {avecDossier && item.folder ? `Dans ${[ ...item.folder.path.slice(1), item.folder.title ].join(" › ") || item.folder.title} · ` : ""}
          {meta(item)}
        </span>
      </Link>
      {octets != null && <span className="hidden w-20 shrink-0 text-right text-sm text-texte-discret sm:block">{tailleLisible(octets)}</span>}
      {telecharger && (
        <a
          href={telecharger}
          className="inline-flex h-10 w-10 shrink-0 items-center justify-center rounded-full text-encre hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
          aria-label={`Télécharger ${item.title}`}
          title="Télécharger"
        >
          <Icon name="telecharger" size={18} />
        </a>
      )}
      {gestes && <MenuElement item={item} onGeste={gestes.onGeste} />}
    </div>
  );
}

// Le type d'un élément, en pastille de couleur : PDF, image, tableur, Drive…
export function Pastille({ item }: { item: ItemBibliotheque }) {
  const { libelle, couleur } = genre(item);
  const [casse, setCasse] = useState(false);
  // Une image se montre en vignette ; tout le reste (et une vignette qui ne
  // charge pas) garde sa pastille de type, plus lisible qu'une page de PDF réduite.
  const vignette = item.file?.content_type?.startsWith("image/") ? item.file.thumbnail_url : null;
  if (vignette && !casse)
    return <img src={vignette} alt="" onError={() => setCasse(true)} className="h-12 w-11 shrink-0 rounded-lg border border-encre/10 object-cover" />;
  return (
    <span className="flex h-12 w-11 shrink-0 items-end justify-center rounded-lg border-[1.5px] bg-white pb-1.5" style={{ borderColor: couleur }}>
      <span className="rounded px-1 text-[10px] font-black leading-4 text-white" style={{ background: couleur }}>
        {libelle}
      </span>
    </span>
  );
}

export function genre(item: ItemBibliotheque): { libelle: string; couleur: string; nom: string } {
  if (item.type === "document") return { libelle: "Doc", couleur: "var(--color-prune)", nom: "Document" };
  if (item.type === "cloud_link") return { libelle: "Drive", couleur: "#1a73e8", nom: "Lien Google Drive" };
  const type = item.file?.content_type ?? "";
  const ext = /\.([a-z0-9]{1,5})$/i.exec(item.file?.filename ?? item.title)?.[1]?.toUpperCase();
  if (type === "application/pdf") return { libelle: "PDF", couleur: "#a3271f", nom: "PDF" };
  if (type.startsWith("image/")) return { libelle: ext ?? "IMG", couleur: "var(--color-vert-action)", nom: "Image" };
  if (/sheet|excel|csv/.test(type)) return { libelle: ext ?? "XLS", couleur: "var(--color-vert-action-fort)", nom: "Tableur" };
  if (/word|opendocument\.text/.test(type)) return { libelle: ext ?? "DOC", couleur: "#234766", nom: "Texte" };
  if (type.startsWith("video/")) return { libelle: ext ?? "VID", couleur: "#234766", nom: "Vidéo" };
  if (type.startsWith("audio/")) return { libelle: ext ?? "SON", couleur: "#234766", nom: "Son" };
  return { libelle: ext ?? "FIC", couleur: "var(--color-texte-discret)", nom: ext ? `Fichier ${ext}` : "Fichier" };
}

export function meta(item: ItemBibliotheque): string {
  const morceaux = [ item.type === "vault" ? "Dossier" : genre(item).nom ];
  if (item.file?.byte_size != null) morceaux.push(tailleLisible(item.file.byte_size));
  const quand = quandLisible(item.type === "document" ? item.updated_at : item.created_at);
  const verbe = item.type === "document" ? "modifié" : "ajouté";
  const qui = item.creator?.name ? ` par ${item.creator.name}` : "";
  if (quand) morceaux.push(`${verbe}${qui} ${quand}`);
  return morceaux.join(" · ");
}

// « aujourd'hui à 16:37 », « hier à 9:05 », « le 16 nov. », « le 3 mars 2025 ».
export function quandLisible(iso: string, maintenant = new Date()): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  const heure = d.toLocaleTimeString("fr-BE", { hour: "2-digit", minute: "2-digit" });
  const jour = (x: Date) => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
  const ecart = Math.round((jour(maintenant) - jour(d)) / 86_400_000);
  if (ecart === 0) return `aujourd’hui à ${heure}`;
  if (ecart === 1) return `hier à ${heure}`;
  const options: Intl.DateTimeFormatOptions =
    d.getFullYear() === maintenant.getFullYear() ? { day: "numeric", month: "short" } : { day: "numeric", month: "short", year: "numeric" };
  return `le ${d.toLocaleDateString("fr-BE", options)}`;
}

function contenu(c?: { folders: number; files: number }): string {
  if (!c || (c.folders === 0 && c.files === 0)) return "Vide";
  const parts = [];
  if (c.folders) parts.push(`${c.folders} dossier${c.folders > 1 ? "s" : ""}`);
  if (c.files) parts.push(`${c.files} fichier${c.files > 1 ? "s" : ""}`);
  return parts.join(" · ");
}

// Sous le titre : « 4 dossiers · 8 fichiers (7,7 Mo) », ou « Ce dossier est vide. »
export function resume(items: ItemBibliotheque[]): string {
  const nbDossiers = items.filter((i) => i.type === "vault").length;
  const autres = items.filter((i) => i.type !== "vault");
  if (nbDossiers === 0 && autres.length === 0) return "Ce dossier est vide.";
  const octets = autres.reduce((s, i) => s + (i.file?.byte_size ?? 0), 0);
  const parts = [];
  if (nbDossiers) parts.push(`${nbDossiers} dossier${nbDossiers > 1 ? "s" : ""}`);
  if (autres.length) parts.push(`${autres.length} fichier${autres.length > 1 ? "s" : ""}${octets ? ` (${tailleLisible(octets)})` : ""}`);
  return parts.join(" · ");
}

const poids = (i: ItemBibliotheque) => i.file?.byte_size ?? (i.contents ? i.contents.files + i.contents.folders : 0);

export function trier(items: ItemBibliotheque[], tri: Tri): ItemBibliotheque[] {
  const parNom = (a: ItemBibliotheque, b: ItemBibliotheque) => a.title.localeCompare(b.title, "fr", { sensitivity: "base", numeric: true });
  const copie = [ ...items ];
  if (tri === "recents") return copie.sort((a, b) => (a.updated_at < b.updated_at ? 1 : a.updated_at > b.updated_at ? -1 : parNom(a, b)));
  if (tri === "taille") return copie.sort((a, b) => poids(b) - poids(a) || parNom(a, b));
  return copie.sort(parNom);
}

function Resultats({ terme, items, chargement }: { terme: string; items: ItemBibliotheque[]; chargement: boolean }) {
  if (chargement) return <Skeleton label="Recherche en cours" lignes={3} />;
  if (items.length === 0)
    return (
      <p className="rounded-2xl border border-dashed border-encre/20 bg-fond-vide p-8 text-center text-texte-discret">
        Rien ne s’appelle « {terme} » ici.
      </p>
    );
  return (
    <>
      <h2 className="m-0 mb-3 text-secondaire font-black uppercase tracking-widest text-texte-discret">
        {items.length} résultat{items.length > 1 ? "s" : ""}
      </h2>
      <ul className="m-0 list-none overflow-hidden rounded-2xl border border-encre/10 bg-white p-0">
        {items.map((i) => (
          <li key={i.id} className="border-t border-encre/10 first:border-t-0">
            <LigneFichier item={i} avecDossier />
          </li>
        ))}
      </ul>
    </>
  );
}

// Un dossier vide : une grande zone où glisser des fichiers depuis l'ordinateur
// (le dépôt lui-même est pris par toute la fenêtre, `useFileDrop`).
function ZoneDeDepot({
  ecriture,
  survol,
  onChoisir,
  onCreer,
}: {
  ecriture: boolean;
  survol: boolean;
  onChoisir: () => void;
  onCreer: (quoi: "document" | "lien") => void;
}) {
  if (!ecriture)
    return <p className="rounded-2xl border border-dashed border-encre/20 bg-fond-vide p-8 text-center text-texte-discret">Ce dossier est vide.</p>;
  return (
    <div
      data-help="library-drop-zone"
      className={`flex min-h-80 flex-col items-center justify-center rounded-3xl border-2 border-dashed p-8 text-center ${survol ? "border-prune bg-tuile-lavande" : "border-encre/15 bg-fond-vide"}`}
    >
      <span className="text-prune">
        <Icon name="envoyer" size={40} />
      </span>
      <h2 className="m-0 mt-3 text-h3 font-black text-encre">Glisse des fichiers ici</h2>
      <p className="m-0 mt-2 max-w-md text-texte-discret">
        ou{" "}
        <button type="button" onClick={onChoisir} className="font-bold text-prune underline underline-offset-2">
          choisis-les sur ton ordinateur
        </button>
        . PDF, photos, tableurs : tout passe.
      </p>
      <p className="m-0 mt-3 text-sm text-texte-discret">
        Tu peux aussi créer un{" "}
        <button type="button" onClick={() => onCreer("document")} className="font-bold text-prune underline underline-offset-2">
          document
        </button>{" "}
        ou ajouter un{" "}
        <button type="button" onClick={() => onCreer("lien")} className="font-bold text-prune underline underline-offset-2">
          lien Google Drive
        </button>
        .
      </p>
    </div>
  );
}
