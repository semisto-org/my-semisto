import { FormEvent, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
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

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full bg-prune px-4 text-bouton font-bold text-white no-underline hover:bg-prune-fonce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-9";
const boutonSecondaire =
  "inline-flex min-h-11 items-center justify-center rounded-full border border-encre/20 bg-white px-4 text-bouton font-bold text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";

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

  const envoyerFichiers = (liste: FileList | null) => {
    if (!liste?.length || !me?.current_hub?.id) return;
    setRefus(null);
    deposer.mutate(
      { parentId: data.id, hubId: me.current_hub.id, fichiers: Array.from(liste) },
      {
        onError: (err) => setRefus(err instanceof ApiError ? err.code : "Erreur"),
        onSuccess: (r) => {
          if (r.echecs.length) setRefus(r.echecs.map((e) => `${e.nom} (${e.code})`).join(" · "));
        },
      },
    );
  };

  return (
    <div className="mx-auto max-w-5xl px-4 py-8 md:px-8">
      <nav className="mb-4 flex flex-wrap gap-2 text-sm text-texte-discret">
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

      <header className="mb-6 flex flex-wrap items-end justify-between gap-4">
        <div>
          <p className="m-0 text-secondaire font-black uppercase tracking-widest text-vert-action-fort">Bibliothèque</p>
          <h1 className="m-0 mt-1 text-h1 font-black text-encre">{data.title}</h1>
        </div>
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
                envoyerFichiers(e.target.files);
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
          Ce dossier est vide. Ajoute un document, un fichier ou un lien.
        </p>
      ) : (
        <ul className="m-0 grid list-none grid-cols-2 gap-3 p-0 sm:grid-cols-3 md:grid-cols-4">
          {data.items.map((item) => (
            <li key={item.id}>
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
