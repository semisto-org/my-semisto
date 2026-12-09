class CampfireLinesController < ApplicationController
  before_action :require_hub

  def create
    recording = visible_recording!("Campfire", params[:campfire_id])
    # #597 — `rich_body` est ce que poste le composer depuis qu'il porte
    # l'éditeur riche ; `body` reste permis, c'est la voie des chatbots (jeton
    # API) et celle du repli sans JS.
    p = params.require(:campfire_line).permit(:body, :rich_body, :voice_note, :attachment, :reply_to_id, :thread_parent_id, :also_in_channel, attachments: [])
    # #110 — build then attach so a voice-note-only line stays valid (the model
    # allows a blank body when a voice note is attached) and the audio guard runs
    # atomically on save!.
    # #796 — `reply_to_id` est cherché DANS le salon : une ligne d'un autre salon
    # citée ici fuiterait son contenu à des gens qui n'y ont pas accès.
    reply_to = recording.recordable.lines.find_by(id: p[:reply_to_id].presence)
    # #1444 — répondre dans un fil : la racine est cherchée DANS le salon, et
    # « Envoyer aussi dans le canal » est coché sauf refus explicite.
    racine = p[:thread_parent_id].present? ? recording.recordable.lines.find(p[:thread_parent_id]) : nil
    dans_le_canal = racine.nil? || p[:also_in_channel] != "0"
    line = recording.recordable.lines.new(creator: Current.user, body: p[:body], rich_body: p[:rich_body],
                                          reply_to: reply_to, thread_parent: racine, also_in_channel: dans_le_canal)
    line.voice_note.attach(p[:voice_note]) if p[:voice_note].present?
    # Plusieurs fichiers d'un coup (glisser-déposer, sélection multiple) : une
    # ligne ne porte qu'UN fichier (`has_one_attached`), alors le premier part
    # avec le texte et chacun des suivants devient sa propre ligne, juste après.
    # `attachment` (singulier) reste la voie de l'API et des anciens clients.
    fichiers = [ p[:attachment], *Array(p[:attachments]) ].compact_blank
    line.attachment.attach(fichiers.first) if fichiers.any?
    CampfireLine.transaction do
      line.save!
      fichiers.drop(1).each do |fichier|
        suivante = recording.recordable.lines.new(creator: Current.user, thread_parent: racine, also_in_channel: dans_le_canal)
        suivante.attachment.attach(fichier)
        suivante.save!
      end
    end
    retour_au_chat messagerie_salon_path(recording), messagerie: messagerie_salon_path(recording)
  end

  # Le menu ··· d'une ligne, rendu à la demande (2026-10-28) : la Messagerie ne
  # le pose plus dans chacune des 100 lignes du canal, il arrive dans un
  # `turbo-frame` paresseux à l'ouverture du ···. Mêmes droits que ceux que la
  # ligne lisait en le rendant sur place.
  def menu
    @recording = visible_recording!("Campfire", params[:campfire_id])
    line = @recording.recordable.lines.find(params[:id])
    en_fil = params[:en_fil].present?
    ecriture = !lecture_seule?(@recording)
    render partial: "campfire_lines/menu_frame", locals: {
      line: line, campfire: @recording, en_fil: en_fil, ecriture: ecriture,
      modifiable: ecriture && line.editable_by?(Current.user), supprimable: line.destroyable_by?(Current.user)
    }
  end

  # 1052 — éditer SA propre ligne (parité Basecamp art. 1052).
  #
  # Le droit se lit sur le modèle (#576) : le menu ··· de la vue lit le MÊME
  # prédicat pour décider s'il affiche l'item. Deux copies de la règle, c'est un
  # menu qui promet un geste que le serveur refuse.
  def update
    recording = visible_recording!("Campfire", params[:campfire_id])
    line = recording.recordable.lines.find(params[:id])
    return head :forbidden unless line.editable_by?(Current.user)

    # `update!` reçoit les paramètres permis TELS QUELS : ce qui n'a pas été
    # envoyé n'est pas assigné. Un `body: p[:body]` explicite viderait le corps
    # texte d'une ligne éditée par le seul éditeur riche.
    line.update!(params.require(:campfire_line).permit(:body, :rich_body))
    retour_au_chat messagerie_salon_path(recording), messagerie: messagerie_salon_path(recording)
  end

  # 1052 — supprimer SA propre ligne (« disparaît pour tout le monde »).
  def destroy
    recording = visible_recording!("Campfire", params[:campfire_id])
    line = recording.recordable.lines.find(params[:id])
    return head :forbidden unless line.destroyable_by?(Current.user)

    line.destroy!
    retour_au_chat messagerie_salon_path(recording), messagerie: messagerie_salon_path(recording)
  end

  # #1445 — l'auteur retire l'aperçu de son lien. Le retrait tient : une
  # modification du message ne le fait pas revenir.
  def masquer_apercu
    recording = visible_recording!("Campfire", params[:campfire_id])
    line = recording.recordable.lines.find(params[:id])
    return head :forbidden unless line.editable_by?(Current.user)

    line.masquer_apercu!
    retour_au_chat messagerie_salon_path(recording), messagerie: messagerie_salon_path(recording)
  end

  # 🚀 Boost a chat line (ISC-183/184). Same polymorphic annexe as messages and
  # pings; no length cap (ISC-185), default 🙌.
  def boost
    recording = visible_recording!("Campfire", params[:campfire_id])
    line = recording.recordable.lines.find(params[:id])
    line.boost!(booster: Current.user, content: params[:content].to_s.strip.presence || "🙌")
    retour_au_chat messagerie_salon_path(recording), messagerie: messagerie_salon_path(recording)
  end

  # ISC-186 — remove your OWN chat-line boost only.
  def remove_boost
    recording = visible_recording!("Campfire", params[:campfire_id])
    line = recording.recordable.lines.find(params[:id])
    boost = line.boosts.find(params[:boost_id])
    return head :forbidden unless boost.removable_by?(Current.user)

    # #797 — passe par le modèle : c'est lui qui rediffuse la ligne, donc la
    # pastille disparaît aussi chez les autres.
    line.remove_boost!(boost)
    retour_au_chat messagerie_salon_path(recording), messagerie: messagerie_salon_path(recording)
  end
end
