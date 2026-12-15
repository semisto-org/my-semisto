module Api
  module V1
    # ISC-401 — le chat, enfin joignable : lire et poster les lignes d'un
    # Campfire. L'annexe CampfireLine s'expose via SON recording (le patron de
    # QuestionParticipant), jamais en ressource parallèle. Éditer/supprimer
    # restent bornés à SA propre ligne, comme à l'écran (le prédicat du modèle).
    class CampfireLinesController < BaseController
      before_action { require_scope!(:projecto) }

      LIMIT = 100

      # #1444 — `thread_parent_id` donné : les réponses de CE fil seulement.
      def index
        lines = campfire_recording.recordable.lines
        lines = lines.where(thread_parent_id: params[:thread_parent_id]) if params[:thread_parent_id].present?
        lines = lines.order(created_at: :desc).offset(params[:offset].to_i).limit(LIMIT)
          .includes(:creator, :chatbot, :boosts, attachment_attachment: :blob, voice_note_attachment: :blob)
        render json: { lines: lines.map { |l| serialize(l) } }
      end

      def create
        body = params[:body].to_s
        return render_error("body_required", :unprocessable_content) if body.blank?

        # #796 — parité avec l'écran : une ligne peut répondre à une autre. La
        # ligne visée est cherchée DANS ce salon, sinon un id d'ailleurs
        # ferait fuiter le contenu cité à qui n'y a pas accès.
        reply_to = campfire_recording.recordable.lines.find_by(id: params[:reply_to_id].presence)
        # #1444 — répondre dans un fil : la racine est cherchée DANS ce salon.
        racine = campfire_recording.recordable.lines.find_by(id: params[:thread_parent_id].presence)
        return render_error("thread_parent_not_found", :unprocessable_content) if params[:thread_parent_id].present? && racine.nil?

        line = campfire_recording.recordable.lines.create!(creator: Current.user, body: body, reply_to: reply_to,
                                                           thread_parent: racine,
                                                           also_in_channel: params.fetch(:also_in_channel, true).to_s != "false")
        render json: { line: serialize(line) }, status: :created
      end

      def update
        line = campfire_recording.recordable.lines.find(params[:id])
        return render_error("forbidden", :forbidden) unless line.editable_by?(Current.user)
        # Comme l'écran (`campfire_lines#update`) : le riche (`rich_body`, HTML de
        # l'éditeur) ou le texte (`body`) ; ce qui n'est pas envoyé n'est pas touché.
        line.update!(params[:rich_body].present? ? { rich_body: params[:rich_body] } : { body: params.require(:body) })
        render json: { line: serialize(line) }
      end

      def destroy
        line = campfire_recording.recordable.lines.find(params[:id])
        return render_error("forbidden", :forbidden) unless line.destroyable_by?(Current.user)
        line.destroy!
        head :no_content
      end

      # Parité interface ↔ API — 🚀 BOOSTER une ligne (ISC-183/186), et retirer
      # SON boost. Les mêmes méthodes que l'écran (`CampfireLine#boost!` notifie
      # l'auteur et rediffuse la ligne, `#remove_boost!` rediffuse), la même
      # garde (`Boost#removable_by?`).
      # v2 : un salon de projet ARCHIVÉ se lit, on n'y réagit plus. L'écran v1
      # ne pose pas la grille de réaction en lecture seule (`_menu`, `ecriture`) ;
      # la garde du modèle se tait pour une annexe hors spine, alors la porte le dit.
      def boost
        return render_read_only_project if campfire_recording.bucket&.archived?

        line = campfire_recording.recordable.lines.find(params[:id])
        line.boost!(booster: Current.user, content: params[:content].to_s.strip.presence || "🙌")
        render json: { line: serialize(line.reload) }, status: :created
      end

      def unboost
        return render_read_only_project if campfire_recording.bucket&.archived?

        line = campfire_recording.recordable.lines.find(params[:id])
        boost = line.boosts.find(params.require(:boost_id))
        return render_error("forbidden", :forbidden) unless boost.removable_by?(Current.user)

        line.remove_boost!(boost)
        render json: { line: serialize(line.reload) }
      end

      # #1445 : l'auteur retire l'aperçu de son lien (`campfire_lines#masquer_apercu`,
      # même prédicat). Dans un salon archivé, la garde du modèle refuse.
      def hide_preview
        line = campfire_recording.recordable.lines.find(params[:id])
        return render_error("forbidden", :forbidden) unless line.editable_by?(Current.user)

        line.masquer_apercu!
        head :no_content
      end

      private

      def campfire_recording
        @campfire_recording ||= visible_recordings.where(recordable_type: "Campfire").find(params[:recording_id])
      end

      def serialize(line)
        {
          id: line.id,
          body: line.body,
          author: line.creator&.full_name || line.chatbot&.name, # #1063 (ISC-968 c)
          author_id: line.creator_id,
          reply_to_id: line.reply_to_id,
          thread_parent_id: line.thread_parent_id,
          also_in_channel: line.also_in_channel,
          thread_replies_count: line.thread_replies_count,
          last_thread_reply_at: line.last_thread_reply_at,
          chatbot_id: line.chatbot_id,
          created_at: line.created_at,
          boosts: line.boosts.map { |b| { id: b.id, content: b.content, booster_id: b.booster_id } },
          # Le fichier posté avec le trombone et la note vocale, dans le bloc
          # fichier habituel (FileDownload : download_url signé, 30 min). Sans
          # eux, un client qui recopie le chat (Terranova) n'avait que le texte,
          # et une ligne « fichier seul » arrivait vide (v1 #1899, porté en v2).
          attachment: (FileDownload.payload(line.attachment.blob) if line.attachment.attached?),
          voice_note: (FileDownload.payload(line.voice_note.blob) if line.voice_note.attached?)
        }
      end
    end
  end
end
