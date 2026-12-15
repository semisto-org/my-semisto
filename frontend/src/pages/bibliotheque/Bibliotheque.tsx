import { FormEvent, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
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
  type ItemBibliotheque,
} from "../../api/bibliotheque";
import { Icon } from "../../ui/Icon";
import { Skeleton } from "../../ui/Retours";
import { AccesDuDossier } from "./AccesDuDossier";
import { BandeauAnnonce, useAnnonceRecue } from "./annonceRecue";
import { useFileDrop } from "./fileDrop";

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full bg-prune px-4 text-bouton font-bold text-white no-underline hover:bg-prune-fonce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-9";
const boutonSecondaire =
  "inline-flex min-h-11 items-center justify-center rounded-full border border-encre/20 bg-white px-4 text-bouton font-bold text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";

const fileCount = (n: number) => (n === 1 ? "1 fichier" : `${n} fichiers`);
const failureReason = (code: string) =>
  code === "too_large"
    ? `plus de ${tailleLisible(TAILLE_MAX_FICHIER_PROJET)}`
    : code === "directory"
      ? "un dossier ne s'envoie pas, dépose ses fichiers"
      : code === "bibliotheque_forbidden"
        ? "tu n'as pas accès à ce dossier"
        : "envoi interrompu, réessaie";

// Les fichiers de la Bibliothèque arrivent par « Déposer un fichier » ou glissés
// depuis l'ordinateur : dans le dossier ouvert, ou dans celui dont on survole la carte.
export function Bibliotheque() {
  const { dossierId } = useParams();
  const navigate = useNavigate();
  const { data: me } = useMe();
  const { data, isLoading, error } = useBibliotheque(dossierId);
  const creerDossier = useCreerDossier();
  const creerDocument = useCreerDocument();
  const creerLien = useCreerLien();
  const deposer = useDeposerFichiersBibliotheque();
  const fichierRef = useRef<HTMLInputElement>(null);
  const [menu, setMenu] = useState<"dossier" | "document" | "lien" | null>(null);
  const [titre, setTitre] = useState("");
  const [url, setUrl] = useState("");
  const [refus, setRefus] = useState<string | null>(null);
  const annonce = useAnnonceRecue();
  const [progress, setProgress] = useState(0);
  const [sending, setSending] = useState("");
  const [sent, setSent] = useState("");
  const [failure, setFailure] = useState<string | null>(null);

  const hubId = me?.current_hub?.id ?? null;
  const folderName = (id: number) => (id === data?.id ? data.title : (data?.items.find((i) => i.id === id)?.title ?? "ce dossier"));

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
          report([...refused, ...r.echecs]);
        },
        onError: () => setFailure("Les fichiers n'ont pas pu être envoyés. Réessaie."),
      },
    );
  };

  const dropTarget = useFileDrop(Boolean(data?.writable) && hubId !== null, (target, { files, directories }) => {
    if (data) sendFiles(target.folderId ?? data.id, files, directories);
  });

  if (isLoading) {
    return (
      <div className="m-8">
        <Skeleton label="Chargement de la Bibliothèque" lignes={6} />
      </div>
    );
  }
  if (error || !data) {
    const code = error instanceof ApiError ? error.code : "unknown";
    return (
      <p className="m-8 text-encre">
        {code === "bibliotheque_forbidden"
          ? "La Bibliothèque est réservée aux membres actifs du collectif."
          : "Ce dossier est introuvable."}
      </p>
    );
  }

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

  return (
    <div className="mx-auto max-w-5xl px-4 py-8 md:px-8">
      {/* À la racine, le fil ne dirait que le titre de la page. */}
      {!data.root && (
        <nav aria-label="Fil d'Ariane" className="mb-4 flex flex-wrap gap-2 text-sm text-texte-discret">
          {data.breadcrumb.map((m, i) => (
            <span key={m.id} className="flex items-center gap-2">
              {i > 0 && <span aria-hidden>/</span>}
              {i === data.breadcrumb.length - 1 ? (
                <span className="font-semibold text-encre">{m.title}</span>
              ) : (
                <Link to={i === 0 ? "/bibliotheque" : `/bibliotheque/dossiers/${m.id}`} className="text-prune underline-offset-2 hover:underline">
                  {m.title}
                </Link>
              )}
            </span>
          ))}
        </nav>
      )}

      <header className="mb-6 flex flex-wrap items-end justify-between gap-4">
        <h1 className="m-0 text-h1 font-black text-encre">{data.title}</h1>
        {data.writable && (
          <div className="flex flex-wrap gap-2">
            <button type="button" className={boutonSecondaire} onClick={() => setMenu("dossier")}>
              Nouveau dossier
            </button>
            <button type="button" className={boutonSecondaire} onClick={() => setMenu("document")}>
              Nouveau document
            </button>
            <button type="button" className={boutonSecondaire} onClick={() => fichierRef.current?.click()} disabled={deposer.isPending}>
              {deposer.isPending ? "Envoi…" : "Déposer un fichier"}
            </button>
            <input
              ref={fichierRef}
              type="file"
              className="sr-only"
              multiple
              onChange={(e) => {
                sendFiles(data.id, Array.from(e.target.files ?? []));
                e.target.value = "";
              }}
            />
            <button type="button" className={bouton} onClick={() => setMenu("lien")}>
              Lien Google Drive
            </button>
          </div>
        )}
      </header>

      <BandeauAnnonce texte={annonce} />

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
        <form onSubmit={soumettre} className="mb-8 rounded-2xl border border-encre/10 bg-white p-4 shadow-sm">
          <p className="m-0 mb-3 font-bold text-encre">
            {menu === "dossier" ? "Nouveau dossier" : menu === "document" ? "Nouveau document" : "Lien Google Drive"}
          </p>
          <label className="mb-3 block text-sm font-medium text-encre">
            Titre
            <input className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2" value={titre} onChange={(e) => setTitre(e.target.value)} required={menu !== "lien"} />
          </label>
          {menu === "lien" && (
            <label className="mb-3 block text-sm font-medium text-encre">
              Adresse
              <input className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2" value={url} onChange={(e) => setUrl(e.target.value)} required type="url" placeholder="https://drive.google.com/…" />
            </label>
          )}
          {refus && <p className="mb-3 text-sm text-rouge">{refus}</p>}
          <div className="flex gap-2">
            <button type="submit" className={bouton}>
              Créer
            </button>
            <button type="button" className={boutonSecondaire} onClick={() => setMenu(null)}>
              Annuler
            </button>
          </div>
        </form>
      )}

      {data.items.length === 0 ? (
        <p className="rounded-2xl border border-dashed border-encre/20 bg-fond-vide p-8 text-center text-texte-discret">
          Ce dossier est vide. Ajoute un document ou un lien, ou glisse des fichiers ici.
        </p>
      ) : (
        <ul className="m-0 grid list-none grid-cols-2 gap-3 p-0 sm:grid-cols-3 md:grid-cols-4">
          {data.items.map((item) => (
            <li
              key={item.id}
              data-drop-folder={item.type === "vault" ? item.id : undefined}
              className={item.type === "vault" && dropTarget?.folderId === item.id ? "rounded-2xl outline-2 outline-offset-2 outline-prune" : undefined}
            >
              <Carte item={item} />
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Carte({ item }: { item: ItemBibliotheque }) {
  const href =
    item.type === "vault"
      ? `/bibliotheque/dossiers/${item.id}`
      : item.type === "document"
        ? `/bibliotheque/documents/${item.id}`
        : item.type === "upload"
          ? `/bibliotheque/fichiers/${item.id}`
          : `/bibliotheque/liens/${item.id}`;

  const vignette = item.file?.thumbnail_url;
  const type = item.file?.content_type ?? "";

  return (
    <Link
      to={href}
      className="flex flex-col overflow-hidden rounded-2xl border border-encre/10 bg-white text-encre no-underline shadow-sm transition hover:border-prune/40 focus-visible:outline-2 focus-visible:outline-prune"
    >
      <div className="flex aspect-square items-center justify-center bg-fond-vide">
        {vignette ? (
          <img src={vignette} alt="" className="h-full w-full object-cover" />
        ) : item.type === "vault" ? (
          <Icon name="projets" size={40} label="Dossier" />
        ) : item.type === "document" ? (
          <Icon name="notes" size={40} label="Document" />
        ) : item.type === "cloud_link" ? (
          <span className="rounded-full bg-[#1a73e8] px-3 py-2 text-sm font-bold text-white">Drive</span>
        ) : type.startsWith("image/") ? (
          <Icon name="oeil" size={40} label="Image" />
        ) : type === "application/pdf" ? (
          <span className="text-lg font-black text-prune">PDF</span>
        ) : (
          <Icon name="brouillons" size={40} label="Fichier" />
        )}
      </div>
      <div className="flex items-start gap-1 p-3">
        <span className="min-w-0 flex-1 truncate text-sm font-semibold">{item.title}</span>
        {item.restricted && <span className="shrink-0 text-xs text-texte-discret">restreint</span>}
      </div>
    </Link>
  );
}
