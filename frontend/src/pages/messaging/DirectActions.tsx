import { useRef, useState, type ChangeEvent } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { sendFile, readableSize } from "../../api/directUpload";
import { useCover, useDirectFiles, type Conversation, type ConversationFile } from "../../api/messaging";
import { longDate, dayOf } from "../../lib/dates";
import { threadLink, linkToMessage } from "./Thread";
import { Dialog } from "./Management";

// Les derniers gestes v1 d'un message direct (`pings/show`, `pings/files`) :
// l'image de couverture d'un groupe, et « Voir tous les fichiers ».

// Gestion importe ce fichier : rien de lui n'est lu au chargement du module
// (seulement au rendu), sinon le paquet de production tombe sur un cycle.
const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold ${focus}`;
// Ce que la v1 sait réduire en visage (`variant`), donc ce que le serveur accepte.
const IMAGES = "image/png,image/jpeg,image/gif,image/webp";

// ── L'image de couverture d'un groupe ──────────────────────────────────────
// Comme la v1 (#890) : choisir l'image l'applique aussitôt, sans second bouton.
export function CoverDialog({ hubId, c, say, fermer: close }: { hubId: number | null; c: Conversation; say: (p: string) => void; fermer: () => void }) {
  const cover = useCover(hubId, c.id);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const field = useRef<HTMLInputElement>(null);
  const busy = sending || cover.isPending;

  const choose = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file || busy) return;
    if (!IMAGES.split(",").includes(file.type)) return setError("Choisis une image JPEG, PNG, GIF ou WebP.");
    setError(null);
    setSending(true);
    try {
      const signedId = await sendFile(file, { hubId });
      await cover.mutateAsync(signedId);
      say(c.couverture ? "Image de couverture changée." : "Image de couverture posée.");
      close();
    } catch (x) {
      const code = x instanceof ApiError ? x.code : "";
      setError(
        code === "not_an_image" ? "Choisis une image JPEG, PNG, GIF ou WebP." : code === "too_large" ? "Cette image dépasse 100 Mo." : "L'image n'a pas pu être posée. Réessaie.",
      );
      field.current?.focus();
    } finally {
      setSending(false);
    }
  };

  const remove = () => {
    if (busy || !window.confirm("Retirer l'image de couverture de cette conversation ?")) return;
    cover.mutate(null, {
      onSuccess: () => {
        say("Image de couverture retirée.");
        close();
      },
      onError: () => setError("L'image n'a pas pu être retirée. Réessaie."),
    });
  };

  return (
    <Dialog titre="Image de couverture" fermer={close}>
      {c.couverture ? (
        <img src={c.couverture} alt="Image de couverture actuelle" className="h-24 w-24 self-center rounded-full object-cover" />
      ) : (
        <p className="m-0 text-encre-douce">Ce groupe n'a pas encore d'image.</p>
      )}
      <p className="m-0 text-sm text-texte-discret" id={`aide-couverture-${c.id}`}>
        L'image qui représente cette conversation dans la liste des messages. Choisir un fichier l'applique aussitôt.
      </p>
      <label className={`${buttonClass} cursor-pointer bg-encre text-white has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${busy ? "opacity-60" : ""}`}>
        {sending ? "Envoi de l'image…" : c.couverture ? "Choisir une autre image" : "Choisir une image"}
        <input
          ref={field}
          type="file"
          accept={IMAGES}
          onChange={choose}
          aria-disabled={busy}
          aria-describedby={`aide-couverture-${c.id}`}
          className="sr-only"
        />
      </label>
      <p role="status" className="sr-only">
        {sending ? "Envoi de l'image…" : ""}
      </p>
      {error && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      {c.couverture && (
        <button type="button" onClick={remove} aria-disabled={busy} className={`${buttonClass} text-alerte underline aria-disabled:opacity-60`}>
          Retirer la couverture
        </button>
      )}
    </Dialog>
  );
}

// ── « Voir tous les fichiers » ─────────────────────────────────────────────
export function FileDialog({ hubId, c, fermer: close }: { hubId: number | null; c: Conversation; fermer: () => void }) {
  const files = useDirectFiles(hubId, c.id);
  const navigate = useNavigate();
  const withoutBack = useRef(false);
  const see = (f: ConversationFile) => {
    withoutBack.current = true;
    close();
    navigate(f.dans_le_flux || !f.fil_racine_id ? linkToMessage("direct", c.id, f.message_id, hubId) : threadLink("direct", c.id, f.fil_racine_id, hubId, `message=${f.message_id}`));
  };
  const list = files.data?.fichiers ?? [];

  return (
    <Dialog titre="Fichiers de la conversation" fermer={close} withoutBack={withoutBack}>
      {files.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des fichiers…
        </p>
      ) : files.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les fichiers.</p>
          <button type="button" onClick={() => void files.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : list.length === 0 ? (
        <p role="status" className="m-0 text-texte-discret">
          Aucun fichier posté ici.
        </p>
      ) : (
        <>
          <p role="status" className="m-0 text-sm text-texte-discret">
            {list.length === 1 ? "1 fichier, le plus récent d'abord." : `${list.length} fichiers, le plus récent d'abord.`}
          </p>
          <ul className="m-0 flex list-none flex-col gap-2 p-0">
            {list.map((f) => (
              <li key={f.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border border-encre/10 p-2">
                {f.genre === "image" ? (
                  <img src={f.url} alt="" loading="lazy" className="h-14 w-14 flex-none rounded-lg object-cover" />
                ) : (
                  <span aria-hidden="true" className="flex h-14 w-14 flex-none items-center justify-center rounded-lg bg-tuile-lavande text-xs font-bold text-encre-douce">
                    {f.genre === "pdf" ? "PDF" : "📎"}
                  </span>
                )}
                <div className="flex min-w-0 flex-1 basis-40 flex-col">
                  <a href={f.telechargement} download={f.nom} className={`min-h-11 content-center font-bold text-prune underline [overflow-wrap:anywhere] ${focus}`}>
                    {f.nom}
                    <span className="sr-only">, télécharger</span>
                  </a>
                  <span className="text-xs text-texte-discret [overflow-wrap:anywhere]">
                    {[f.auteur?.name, longDate(dayOf(f.created_at)), readableSize(f.taille)].filter(Boolean).join(" · ")}
                  </span>
                </div>
                <button type="button" onClick={() => see(f)} aria-label={`Voir le message de ${f.nom}`} className={`${buttonClass} ml-auto flex-none px-2 text-sm text-prune underline`}>
                  Voir le message
                </button>
              </li>
            ))}
          </ul>
        </>
      )}
    </Dialog>
  );
}
