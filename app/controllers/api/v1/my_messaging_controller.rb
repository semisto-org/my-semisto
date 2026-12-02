module Api
  module V1
    # v2 : la Messagerie en React (`/app/messagerie`), dans le hub courant (X-Hub-Id,
    # sinon celui de la session), comme l'écran v1 `/messaging`.
    #
    # Les accès sont ceux de `MessagerieController`, sans en réécrire un :
    #   • la colonne : `Messagerie` (salons de mes projets, Chat allumé au projet
    #     et au hub ; mes conversations actives de ce hub) ;
    #   • ouvrir un salon : `Recording.openable_by`, ni à la corbeille ni dans un
    #     outil éteint par le hub (la garde de `visible_recording!`) ;
    #   • ouvrir un message direct : `PingConversation.for_participant` ;
    #   • écrire : la garde du MODÈLE (`ProjectWriteGuarded`, salon d'un projet
    #     archivé) répond `read_only_project`.
    # Les gestes sur un message déjà parti (modifier, supprimer, réagir, masquer
    # l'aperçu) passent par les portes qui existaient avant la v2 :
    # `/recordings/:salon/lines/:id…` et `/pings/:ping/messages/:id…`.
    # Lire ne marque rien : `POST …/read` le fait, comme l'ouverture du panneau v1,
    # après que le client a lu le trait « Nouveaux messages ».
    class MyMessagingController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        render json: { messagerie: vue.sommaire }
      end

      def salon
        render json: vue.salon(salon_demande, avant: params[:before].presence)
      end

      def ping
        render json: vue.ping(conversation_demandee, avant: params[:before].presence)
      end

      def ecrire_salon
        recording = salon_demande
        return render_error("body_required", :unprocessable_content) if corps_vide?

        # Répondre en citant : la ligne citée est cherchée DANS ce salon, comme
        # en v1 (`CampfireLinesController#create`) ; un id d'ailleurs ne cite rien.
        lignes = recording.recordable.lines
        cite = lignes.find_by(id: params[:reply_to_id].presence)
        # #1444, répondre dans un fil : la racine est cherchée DANS ce salon
        # (un id d'ailleurs est un 404, comme en v1).
        racine = lignes.find(params[:thread_parent_id]) if params[:thread_parent_id].present?
        ligne = lignes.create!(creator: Current.user, **corps, reply_to: cite, **dans_le_fil(racine))
        marquer_salon_lu(recording)
        ThreadRead.marquer!(user: Current.user, root: ligne.racine_du_fil) if racine
        render json: { message: vue.message(ligne) }, status: :created
      end

      def ecrire_ping
        conversation = conversation_demandee
        return render_error("body_required", :unprocessable_content) if corps_vide?

        messages = conversation.ping_messages
        cite = messages.find_by(id: params[:reply_to_id].presence)
        racine = messages.find(params[:thread_parent_id]) if params[:thread_parent_id].present?
        message = messages.create!(creator: Current.user, **corps, reply_to: cite, **dans_le_fil(racine))
        conversation.mark_read_for(Current.user)
        ThreadRead.marquer!(user: Current.user, root: message.racine_du_fil) if racine
        render json: { message: vue.message(message) }, status: :created
      end

      # Le panneau d'un fil (#1444) : la racine cherchée DANS la conversation.
      # Lire ne marque rien : `POST …/threads/:fil/read` le fait.
      def fil_salon
        render json: vue.fil(salon_demande, params[:fil])
      end

      def fil_ping
        render json: vue.fil(conversation_demandee, params[:fil])
      end

      def lire_fil_salon
        ThreadRead.marquer!(user: Current.user, root: salon_demande.recordable.lines.find(params[:fil]).racine_du_fil)
        head :no_content
      end

      def lire_fil_ping
        ThreadRead.marquer!(user: Current.user, root: conversation_demandee.ping_messages.find(params[:fil]).racine_du_fil)
        head :no_content
      end

      # La vue « Fils » : ceux que je suis dans ce hub, avec leurs non-lus.
      def fils
        render json: { fils: vue.fils }
      end

      def lire_salon
        marquer_salon_lu(salon_demande)
        head :no_content
      end

      def lire_ping
        conversation_demandee.mark_read_for(Current.user)
        head :no_content
      end

      # Les personnes (et groupes, et « @canal » dans un salon) qu'on peut citer
      # ici : la pièce du typeahead v1 (`MentionsController`, même objet).
      def mentionnables_salon
        recording = visible_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(params[:id])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

        render json: { mentionnables: Mentions::PieceDeChat.new(hub: Current.hub, personnes: recording.bucket.members, canal: true).items.map { mentionnable(_1) } }
      end

      def mentionnables_ping
        personnes = conversation_demandee.participants
        render json: { mentionnables: Mentions::PieceDeChat.new(hub: Current.hub, personnes: personnes).items.map { mentionnable(_1) } }
      end

      private

      # `rich_body` (HTML de l'éditeur, comme le composer v1) ou `body` (texte) :
      # le modèle miroite le riche en texte, que lisent les mentions et Nova.
      def corps
        riche = params[:rich_body].to_s
        riche.present? ? { rich_body: riche } : { body: params[:body].to_s.strip }
      end

      def corps_vide?
        riche = params[:rich_body].to_s
        return ActionText::Content.new(riche).to_plain_text.strip.blank? if riche.present?

        params[:body].to_s.strip.blank?
      end

      # « Envoyer aussi dans le canal » est coché sauf refus explicite, comme en v1.
      def dans_le_fil(racine)
        return {} unless racine

        { thread_parent: racine, also_in_channel: ActiveModel::Type::Boolean.new.cast(params[:also_in_channel]) != false }
      end

      def mentionnable(item)
        { nom: item[:name], inserer: item[:insert], cherche: item[:search], nombre: item[:count], etiquette: item[:tag],
          genre: item[:user] ? "personne" : (item[:insert] == "canal" ? "canal" : "groupe") }
      end

      def vue = @vue ||= Messagerie::PourLApi.new(user: Current.user, hub: Current.hub)

      def salon_demande
        @salon_demande ||= begin
          recording = openable_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(params[:id])
          raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

          recording
        end
      end

      def conversation_demandee
        @conversation_demandee ||= PingConversation.for_participant(Current.user, Current.hub).find(params[:id])
      end

      # Comme `MessagerieController#salon` : le marqueur, puis la boule de la My Bar.
      def marquer_salon_lu(recording)
        CampfireRead.touch_read(user: Current.user, campfire: recording.recordable)
        Notification.broadcast_count_to(Current.user, Current.hub)
      end
    end
  end
end
