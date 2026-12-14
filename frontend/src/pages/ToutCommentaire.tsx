import type { EverythingItem } from "../api/everything";
import { CommentCard } from "../components/CommentCard";
import { NomDePersonne } from "../components/NomDePersonne";
import { envoyerFichier } from "../api/envoiDirect";
import { LecteurNoteVocale } from "./messagerie/Pieces";
import { corpsRiche, dateEtHeure } from "./projet/FilDuRecording";
import { focus } from "./academy/CadreAcademy";
import { Lien } from "./ToutLien";

// Un commentaire de « Tout » > Commentaires, en entier comme sur le fil d'une page
// (v1 `shared/_comment_line`) : son corps, sa note vocale, les fichiers d'une réponse
// reçue par e-mail, ses réactions (et leur retrait), et le menu ••• (réagir, corriger,
// signet, lien, « Prévenus », corbeille). La carte et ses gestes sont ceux de tous les
// fils (`CommentCard`) : chaque geste passe par la spine, dans le hub de l'écran, puis
// relit la liste. Sous le commentaire, d'où il vient : le projet, et un lien vers ce
// qu'il commente.

const taille = (octets: number) => (octets >= 1_048_576 ? `${(octets / 1_048_576).toFixed(1).replace(".", ",")} Mo` : `${Math.max(1, Math.round(octets / 1024))} Ko`);

export function LigneCommentaire({
  item,
  hubId,
  annoncer,
  apresCorbeille,
}: {
  item: EverythingItem;
  hubId: number;
  annoncer: (texte: string) => void;
  apresCorbeille: () => void;
}) {
  const c = item.commentaire;
  if (!c) return null;
  const auteur = c.auteur?.name ?? "Quelqu'un";
  const cible = item.holder ?? item.type_label;
  // Le lien copié mène au fil du commentaire, pas à « Tout » : l'ancre du fil React
  // est `#comment-<id>`, celle de la v1 `#comment_<id>` (`comment_anchor`).
  const origine = window.location.origin;
  const permalien = "app" in item.lien ? `${origine}/app${item.lien.app}#comment-${c.id}` : `${origine}${item.lien.v1}#comment_${c.id}`;
  return (
    <CommentCard
      c={c}
      author={auteur}
      authorLink={c.auteur?.id ? <NomDePersonne id={c.auteur.id} name={auteur} hubId={hubId} className="inline-flex min-h-11 items-center text-encre" /> : undefined}
      meta={
        <>
          <time dateTime={c.created_at}>{dateEtHeure(c.created_at)}</time>
          {c.nature === "inbound" && <span className="ml-2 rounded bg-tuile-lavande px-1.5 py-0.5 font-bold text-prune">Réponse reçue par e-mail</span>}
          {c.nature === "reply" && <span className="ml-2 rounded bg-tuile-ble px-1.5 py-0.5 font-bold text-ton-attention">Envoyé par e-mail</span>}
          <span className="ml-2" data-testid="tout-provenance">
            {item.project.name} ·{" "}
            <Lien lien={item.lien} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              Voir « {cible} »
            </Lien>
          </span>
        </>
      }
      body={c.body_html && <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: c.body_html }} />}
      extra={
        <>
          {c.note_vocale && <LecteurNoteVocale note={c.note_vocale} />}
          {c.pieces.length > 0 && (
            <ul aria-label="Fichiers joints" className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0" data-testid="comment-attachments">
              {c.pieces.map((p) => (
                <li key={p.url}>
                  <a href={p.url} download={p.nom} className={`inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-encre/10 px-3 text-sm font-bold text-encre-douce no-underline hover:border-prune/40 ${focus}`}>
                    <span aria-hidden="true">📎</span>
                    <span className="min-w-0 truncate">{p.nom}</span>
                    <span className="flex-none text-xs font-normal text-texte-discret">· {taille(p.taille)}</span>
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
      announce={annoncer}
      onTrashed={apresCorbeille}
      sourceHtml={c.source_html}
      permalien={permalien}
      televerser={c.can_edit ? (f) => envoyerFichier(f, { hubId }) : undefined}
    />
  );
}

