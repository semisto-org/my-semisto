import { FormEvent, useState } from "react";
import type { QueryKey } from "@tanstack/react-query";
import { Link, useParams } from "react-router";
import { useMe } from "../../api/me";
import { texteEnHtml, useCommenterRecording } from "../../api/recordingThread";
import {
  useDocumentBibliotheque,
  useLienBibliotheque,
  useUploadBibliotheque,
} from "../../api/bibliotheque";
import { EditeurCollab } from "../../collab/EditeurCollab";
import { Skeleton } from "../../ui/Retours";
import { BandeauAnnonce, useAnnonceRecue } from "./annonceRecue";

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
  const cles: readonly QueryKey[] = [[ "bibliotheque", genre, id ?? "" ]];
  const commenter = useCommenterRecording(Number(id), cles);
  const annonce = useAnnonceRecue();

  if (query.isLoading) {
    return (
      <div className="m-8">
        <Skeleton label="Chargement du contenu" lignes={8} />
      </div>
    );
  }
  if (query.error || !query.data) {
    return <p className="m-8 text-encre">Ce contenu est introuvable.</p>;
  }

  const data = query.data;
  const commentaires = data.commentaires ?? [];
  const clos = data.commentaires_clos ?? data.comments_closed;
  const parentId = data.parent_id;

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (!me?.current_hub?.id || !texte.trim()) return;
    commenter.mutate(
      { hubId: me.current_hub.id, html: texteEnHtml(texte) },
      { onSuccess: () => setTexte("") },
    );
  };

  return (
    <div className="flex min-h-[calc(100vh-2rem)] flex-col lg:flex-row">
      <section className="min-w-0 flex-1 px-4 py-6 md:px-8">
        <Link to={`/bibliotheque/dossiers/${parentId}`} className="text-sm font-medium text-prune underline-offset-2 hover:underline">
          ← Retour au dossier
        </Link>
        <div className="mt-3">
          <BandeauAnnonce texte={annonce} />
        </div>
        <h1 className="mt-3 text-h1 font-black text-encre">{data.title}</h1>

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
                <div className="prose mt-4 max-w-none" dangerouslySetInnerHTML={{ __html: (data as { notes_html: string | null }).notes_html || "" }} />
              )}
            </div>
          )}
        </div>
      </section>

      <aside className="w-full border-t border-encre/10 bg-canevas lg:w-96 lg:border-l lg:border-t-0">
        <div className="sticky top-0 flex max-h-screen flex-col p-4 md:p-5">
          <h2 className="m-0 text-h3 font-black text-encre">Commentaires</h2>
          <ul className="mt-4 flex-1 list-none space-y-4 overflow-y-auto p-0">
            {commentaires.length === 0 && <li className="text-sm text-texte-discret">Aucun commentaire pour l’instant.</li>}
            {commentaires.map((c) => (
              <li key={c.id} className="rounded-xl bg-white p-3 shadow-sm">
                <p className="m-0 text-sm font-bold text-encre">{c.auteur?.name ?? "Quelqu’un"}</p>
                <div className="prose prose-sm mt-1 max-w-none" dangerouslySetInnerHTML={{ __html: c.body_html || "" }} />
              </li>
            ))}
          </ul>
          {!clos && data.writable && me?.current_hub && (
            <form onSubmit={envoyer} className="mt-4 border-t border-encre/10 pt-4">
              <label className="block text-sm font-medium text-encre">
                Écrire un commentaire
                <textarea
                  className="mt-1 w-full rounded-lg border border-encre/20 px-3 py-2 text-sm"
                  rows={3}
                  value={texte}
                  onChange={(e) => setTexte(e.target.value)}
                  required
                />
              </label>
              <button
                type="submit"
                className="mt-2 inline-flex min-h-10 items-center justify-center rounded-full bg-prune px-4 text-sm font-bold text-white"
                disabled={commenter.isPending}
              >
                Publier
              </button>
            </form>
          )}
          {clos && <p className="mt-4 text-sm text-texte-discret">Les commentaires sont clos.</p>}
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
