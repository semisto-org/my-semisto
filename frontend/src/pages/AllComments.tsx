import type { EverythingItem } from "../api/everything";
import { CommentCard } from "../components/CommentCard";
import { PersonName } from "../components/PersonName";
import { sendFile } from "../api/directUpload";
import { VoiceNoteReader } from "./messaging/Records";
import { richBody as richBodyClass, dateAndHour } from "./project/RecordingThread";
import { focus } from "./academy/AcademyLayout";
import { AppLink } from "./AllLinks";

// Un commentaire de « Tout » > Commentaires, en entier comme sur le fil d'une page
// (v1 `shared/_comment_line`) : son corps, sa note vocale, les fichiers d'une réponse
// reçue par e-mail, ses réactions (et leur retrait), et le menu ••• (réagir, corriger,
// signet, lien, « Prévenus », corbeille). La carte et ses gestes sont ceux de tous les
// fils (`CommentCard`) : chaque geste passe par la spine, dans le hub de l'écran, puis
// relit la liste. Sous le commentaire, d'où il vient : le projet, et un lien vers ce
// qu'il commente.

const size = (bytes: number) => (bytes >= 1_048_576 ? `${(bytes / 1_048_576).toFixed(1).replace(".", ",")} Mo` : `${Math.max(1, Math.round(bytes / 1024))} Ko`);

export function CommentRow({
  item,
  hubId,
  announce,
  afterTrash,
}: {
  item: EverythingItem;
  hubId: number;
  announce: (text: string) => void;
  afterTrash: () => void;
}) {
  const c = item.commentaire;
  if (!c) return null;
  const author = c.auteur?.name ?? "Quelqu'un";
  const target = item.holder ?? item.type_label;
  // Le lien copié mène au fil du commentaire, pas à « Tout » : l'ancre du fil React
  // est `#comment-<id>`, celle de la v1 `#comment_<id>` (`comment_anchor`).
  const origin = window.location.origin;
  const permalink = "app" in item.lien ? `${origin}/app${item.lien.app}#comment-${c.id}` : `${origin}${item.lien.v1}#comment_${c.id}`;
  return (
    <CommentCard
      c={c}
      author={author}
      authorLink={c.auteur?.id ? <PersonName id={c.auteur.id} name={author} hubId={hubId} className="inline-flex min-h-11 items-center text-encre" /> : undefined}
      meta={
        <>
          <time dateTime={c.created_at}>{dateAndHour(c.created_at)}</time>
          {c.nature === "inbound" && <span className="ml-2 rounded bg-tuile-lavande px-1.5 py-0.5 font-bold text-prune">Réponse reçue par e-mail</span>}
          {c.nature === "reply" && <span className="ml-2 rounded bg-tuile-ble px-1.5 py-0.5 font-bold text-ton-attention">Envoyé par e-mail</span>}
          <span className="ml-2" data-testid="tout-provenance">
            {item.project.name} ·{" "}
            <AppLink lien={item.lien} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              Voir « {target} »
            </AppLink>
          </span>
        </>
      }
      body={c.body_html && <div className={richBodyClass} dangerouslySetInnerHTML={{ __html: c.body_html }} />}
      extra={
        <>
          {c.note_vocale && <VoiceNoteReader note={c.note_vocale} />}
          {c.pieces.length > 0 && (
            <ul aria-label="Fichiers joints" className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0" data-testid="comment-attachments">
              {c.pieces.map((p) => (
                <li key={p.url}>
                  <a href={p.url} download={p.nom} className={`inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-encre/10 px-3 text-sm font-bold text-encre-douce no-underline hover:border-prune/40 ${focus}`}>
                    <span aria-hidden="true">📎</span>
                    <span className="min-w-0 truncate">{p.nom}</span>
                    <span className="flex-none text-xs font-normal text-texte-discret">· {size(p.taille)}</span>
                    <span className="sr-only">, télécharger</span>
                  </a>
                </li>
              ))}
            </ul>
          )}
        </>
      }
      hubId={hubId}
      queryKey={["my", "everything", "comments"]}
      announce={announce}
      onTrashed={afterTrash}
      sourceHtml={c.source_html}
      permalink={permalink}
      upload={c.can_edit ? (f) => sendFile(f, { hubId }) : undefined}
    />
  );
}

