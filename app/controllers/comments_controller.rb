class CommentsController < ApplicationController
  include RecordingRouting

  before_action :require_hub

  # ISC-145/365 — un commentaire se pose sur N'IMPORTE QUEL recording : c'est la
  # spine, écrite une fois. Cette table est le SEUL endroit à toucher pour ouvrir
  # un nouveau type — clé = paramètre de la route imbriquée, valeur = route de
  # retour. Avant, un `||` de six termes et un `if/elsif` de six branches se
  # répondaient à distance, et Docs & Files avait été oublié des deux.
  PARENTS = RecordingRouting::COMMENT_PARENT_PATHS
              .transform_keys { |type| :"#{type.underscore}_id" }.freeze

  def create
    key = PARENTS.keys.find { |param| params[param].present? }
    return head :bad_request unless key

    # #1170 (ISC-1072) — même arbitrage que le boost : on résout, et c'est la
    # garde du modèle (`Recordable` → `ProjectWriteGuarded`) qui refuse en 403.
    recording = openable_recordings.find(params[key])
    body = params.require(:comment).permit(:body)[:body]
    # 1100 §4.4 — « reply » fait PARTIR le commentaire par email à l'expéditeur
    # d'origine du forward. Whitelist stricte : un kind inconnu retombe sur
    # interne (jamais une erreur — le formulaire ne produit que les deux).
    # #818 — la liste est celle des kinds COMPOSABLES, pas `KINDS` : « inbound »
    # y a été ajouté pour le courrier reçu, et un formulaire ne doit pas pouvoir
    # fabriquer un message qui se présente comme venu du client.
    # La pièce du projet (bug 2026-08-19) : on ne cite que qui peut VOIR. Le
    # geste complet (liste blanche des kinds, mentions, courriel du reply) vit
    # dans `CommentPosting`, que l'API appelle aussi.
    begin
      comment = CommentPosting.post!(recording, creator: Current.user, body: body, hub: current_hub,
                                                kind: params.dig(:comment, :kind))
    rescue ActiveRecord::RecordInvalid
      # ISC-160 — fil clos (ou reply hors d'un forward) : la naissance est
      # refusée au MODÈLE ; ici on le dit.
      return redirect_back fallback_location: root_path, alert: t("ui.commentaires_clos"), status: :see_other
    end
    # #110 — a comment may carry a voice note (HasVoiceNote). update! runs the
    # audio content-type guard on the write path.
    if (voice_note = params.dig(:comment, :voice_note)).present?
      comment.recordable.update!(voice_note: voice_note)
    end
    redirect_to public_send(PARENTS[key], recording), notice: t("flash.comments.added")
  end

  # #739 — CORRIGER son commentaire, en place, depuis le ··· de sa ligne. C'était
  # le trou le plus voyant du fil de la spine : aucune route d'édition n'existait,
  # donc un commentaire publié avec une faute restait faux pour toujours — le même
  # défaut que les messages avaient avant `messages#edit`.
  #
  # `editable_by?` est lu ICI et par la vue : le menu ne montre « Modifier » qu'à
  # qui le serveur accorderait, et le serveur ne se fie pas au menu.
  def update
    comment = visible_recording!("Comment", params[:id])
    return head :forbidden unless comment.recordable.editable_by?(Current.user)

    body = params.require(:comment).permit(:body)[:body]
    # La même pièce fermée qu'à l'envoi : on ne cite que qui peut VOIR.
    CommentPosting.edit!(comment, actor: Current.user, body: body, hub: current_hub)
    redirect_to comment_return_path(comment), notice: t("flash.comments.updated")
  end

  private

  # #739 — où revenir après un geste sur un commentaire : la page de son PORTEUR,
  # à l'ancre du commentaire. La table vit dans `RecordingRouting` (#782) — un
  # commentaire jeté depuis la spine doit revenir au même endroit que celui-ci.
  def comment_return_path(comment)
    comment_parent_path(comment) || root_path
  end
end
