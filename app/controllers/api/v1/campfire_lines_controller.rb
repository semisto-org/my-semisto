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
          .includes(:creator, :chatbot, :boosts)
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
        line.update!(body: params.require(:body))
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
      def boost
        line = campfire_recording.recordable.lines.find(params[:id])
        line.boost!(booster: Current.user, content: params[:content].to_s.strip.presence || "🙌")
        render json: { line: serialize(line.reload) }, status: :created
      end

      def unboost
        line = campfire_recording.recordable.lines.find(params[:id])
        boost = line.boosts.find(params.require(:boost_id))
        return render_error("forbidden", :forbidden) unless boost.removable_by?(Current.user)

        line.remove_boost!(boost)
        render json: { line: serialize(line.reload) }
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
          boosts: line.boosts.map { |b| { id: b.id, content: b.content, booster_id: b.booster_id } }
        }
      end
    end
  end
end
