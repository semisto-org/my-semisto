import { useCallback, useEffect, useRef, useState } from "react";
import type { QueryKey } from "@tanstack/react-query";
import { Link, useParams } from "react-router";
import { useMe } from "../../api/me";
import {
  useDocumentBibliotheque,
  useLienBibliotheque,
  useUploadBibliotheque,
} from "../../api/bibliotheque";
import { EditeurCollab } from "../../collab/EditeurCollab";
import { PageHeader } from "../../ui/PageHeader";
import { Skeleton } from "../../ui/Retours";
import { BandeauAnnonce, useAnnonceRecue } from "./annonceRecue";
import { Commentaires, corpsRiche } from "../projet/FilDuRecording";

type Genre = "document" | "fichier" | "lien";

export function VisionneuseDocument() {
  return <Visionneuse genre="document" />;
}
export function VisionneuseFichier() {
  return <Visionneuse genre="fichier" />;
}
export function VisionneuseLien() {
  return <Visionneuse genre="lien" />;
}

function Visionneuse({ genre }: { genre: Genre }) {
  const { id } = useParams();
  const doc = useDocumentBibliotheque(genre === "document" ? id : undefined);
  const fichier = useUploadBibliotheque(genre === "fichier" ? id : undefined);
  const lien = useLienBibliotheque(genre === "lien" ? id : undefined);
  const query = genre === "document" ? doc : genre === "fichier" ? fichier : lien;
  const { data: me } = useMe();
  const [texte, setTexte] = useState("");
  const annonceRecue = useAnnonceRecue();
  const [annonce, setAnnonce] = useState("");
  const minuteur = useRef<number | undefined>(undefined);
  // Emptied first, so that the same sentence twice in a row is read out again.
  const annoncer = useCallback((t: string) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  // The key each viewer query is cached under (api/bibliotheque.ts).
  const cles: readonly QueryKey[] = [[ "bibliotheque", genre === "fichier" ? "upload" : genre, id ?? "" ]];

  if (query.isLoading) {
    return (
      <div className="max-w-page">
        <Skeleton label="Chargement du contenu" lignes={8} />
      </div>
    );
  }
  if (query.error || !query.data) {
    return <p className="m-0 text-encre">Ce contenu est introuvable.</p>;
  }

  const data = query.data;
  const parentId = data.parent_id;

  return (
    <div className="flex max-w-page flex-col gap-sections pb-10 lg:flex-row">
      <section className="min-w-0 flex-1">
        <Link to={`/bibliotheque/dossiers/${parentId}`} className="text-sm font-medium text-prune underline-offset-2 hover:underline">
          ← Retour au dossier
        </Link>
        <div className="mt-3">
          <BandeauAnnonce texte={annonceRecue} />
          <PageHeader title={data.title} />
        </div>

        <div className="mt-6">
          {genre === "document" && me && "subject_id" in data && (
            <EditeurCollab
              subjectType="Document"
              subjectId={(data as { subject_id: number }).subject_id}
              recordingId={data.id}
              user={{ id: me.id, name: me.name }}
              writable={data.writable}
              initialHtml={(data as { body_html: string | null }).body_html}
              placeholder="Écrire le document…"
            />
          )}
          {genre === "fichier" && <ApercuFichier file={(data as { file: { preview_url?: string | null; content_type?: string; url?: string } | null }).file} title={data.title} />}
          {genre === "lien" && (
            <div className="rounded-2xl border border-encre/10 bg-white p-6">
              <p className="m-0 text-texte-discret">Lien {(data as { service: string | null }).service || "externe"}</p>
              <a href={(data as { url: string }).url} target="_blank" rel="noreferrer" className="mt-2 inline-block break-all font-semibold text-prune underline-offset-2 hover:underline">
                {(data as { url: string }).url}
              </a>
              {(data as { notes_html: string | null }).notes_html && (
                <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: (data as { notes_html: string | null }).notes_html || "" }} />
              )}
            </div>
          )}
        </div>
      </section>

      <aside className="w-full border-t border-encre/10 lg:w-96 lg:border-l lg:border-t-0">
        <div className="sticky top-0 flex max-h-screen flex-col gap-5 overflow-y-auto pt-5 lg:pl-5 lg:pt-0">
          <p role="status" className="sr-only">
            {annonce}
          </p>
          {me?.current_hub && (
            <Commentaires
              cible={{
                ...data,
                projet: { hub_id: me.current_hub.id, writable: data.writable },
                recordingId: data.id,
                cles,
                genre,
              }}
              annoncer={annoncer}
              texte={texte}
              setTexte={setTexte}
            />
          )}
        </div>
      </aside>
    </div>
  );
}

function ApercuFichier({ file, title }: { file: { preview_url?: string | null; content_type?: string; url?: string } | null; title: string }) {
  if (!file) return <p className="text-texte-discret">Aucun fichier.</p>;
  const type = file.content_type ?? "";
  const src = file.preview_url ?? file.url;
  if (!src) return <p className="text-texte-discret">Aperçu indisponible.</p>;
  if (type.startsWith("image/")) return <img src={src} alt={title} className="max-h-[70vh] w-auto max-w-full rounded-xl object-contain" />;
  if (type === "application/pdf") return <embed src={src} type="application/pdf" title={title} className="h-[70vh] w-full rounded-xl" />;
  if (type.startsWith("audio/")) return <audio controls src={src} className="w-full" />;
  if (type.startsWith("video/")) return <video controls src={src} className="max-h-[70vh] w-full rounded-xl" />;
  return (
    <a href={src} className="font-semibold text-prune underline-offset-2 hover:underline">
      Télécharger le fichier
    </a>
  );
}
