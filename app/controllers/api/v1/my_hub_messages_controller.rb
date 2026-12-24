# frozen_string_literal: true

module Api
  module V1
    # v2 : la section « Discussions » du collectif, hors projet (Michael,
    # 2026-12-15). Comme la Bibliothèque et les Tâches, elle vit dans le seau
    # `Library` du hub et s'ouvre à TOUS les membres actifs, qui y publient tous.
    #
    # Ce qui la distingue d'un tableau de projet :
    #   · un message est visible par tous les membres actifs, ou restreint à un
    #     ou plusieurs groupes (`group_ids`) ; l'auteur le lit toujours ;
    #   · publier prévient TOUJOURS toute l'audience (pas de choix « prévenir ») ;
    #   · ni brouillon, ni publication programmée, ni note vocale ;
    #   · épingler est réservé aux admins du hub ;
    #   · « Nouvelles du mois » y vit (admins seulement, jamais restreinte).
    #
    # Les gestes du fil (commenter, suivre, archiver, marquer lu) passent par
    # la spine, comme ailleurs : `Recording.openable_by` y ouvre le seau aux
    # membres actifs et ferme les messages restreints.
    class MyHubMessagesController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :exiger_membre_actif!
      rescue_from Bibliotheque::AccesRefuse, with: :render_acces_refuse
      rescue_from AudienceDuMessage::GroupeInconnu do
        render_error("unknown_group", :unprocessable_content, field: "group_ids")
      end
      rescue_from Message::CategoryReserved do
        render_error("category_reserved", :forbidden)
      end

      # GET /my/hub_messages?q=&archives=1
      def index
        vue = MessagesDuCollectif.new(Current.user, library, q: params[:q], archives: params[:archives].present?)
        render json: { hub_messages: vue.as_json }
      end

      # GET /my/hub_messages/new : ce que le composeur propose.
      def new
        categories = MySemisto::NouvellesDuMois.proposees(MessagesDuCollectif.categories(library), Current.user)
        render json: { hub_message_composer: {
          projet: MessagesDuCollectif.projet_json(library, Current.user),
          board: { id: board.id, title: board.title },
          categories: categories.map { |c| { id: c.id, label: c.label, news: MySemisto::NouvellesDuMois.categorie?(c) } },
          groupes: MessagesDuCollectif.groupes_du_hub(current_hub, Current.user),
          membres_actifs: Bibliotheque.membres_actifs(current_hub).count
        } }
      end

      # POST /my/hub_messages { title, body, category_id, group_ids }
      def create
        return render_error("impersonation_refused", :forbidden) if impersonating?
        return render_error("title_required", :unprocessable_content, field: "title") if params[:title].blank?

        groupes = AudienceDuMessage.groupes(current_hub, params[:group_ids])
        category = MessageCategory.where(bucket: library, id: params[:category_id]).first
        return render_news_must_be_public if groupes.any? && MySemisto::NouvellesDuMois.categorie?(category)

        body = CorpsRicheAvecPieces.resoudre(params[:body].to_s, user: Current.user, hub: current_hub)
        audience = AudienceDuMessage.destinataires(current_hub, groupes, auteur: Current.user).pluck(:id)
        recording = ApplicationRecord.transaction do
          Message.post!(board, creator: Current.user, title: params[:title], body: body,
                               category_id: category&.id, notify: "selected", notify_user_ids: audience) do |rec|
            AudienceDuMessage.appliquer!(rec, groupes)
          end
        end
        render json: { message: { id: recording.id } }, status: :created
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "body")
      end

      # GET /my/hub_messages/:id
      def show
        vue = MessageDuCollectif.new(Current.user, library, params[:id])
        noter_la_visite(vue.message)
        render json: { hub_message: vue.as_json }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      # PATCH /my/hub_messages/:id { title?, body?, category_id?, group_ids? }
      # L'auteur ou un admin du hub. Élargir l'audience prévient, une fois,
      # celles et ceux qui la rejoignent ; la restreindre ne prévient personne.
      def update
        vue = MessageDuCollectif.new(Current.user, library, params[:id])
        message = vue.message
        return render_error("not_editable", :forbidden) unless message.recordable.editable_by?(Current.user)
        return render_error("title_required", :unprocessable_content, field: "title") if params.key?(:title) && params[:title].blank?
        return render_error("body_not_editable", :unprocessable_content) if params.key?(:body) && !vue.body_editable?

        attrs = params.permit(:title, :body, :category_id).to_h
        if attrs.key?("body")
          attrs["body"] = CorpsRicheAvecPieces.resoudre(attrs["body"], user: Current.user, hub: current_hub,
                                                        existants: CorpsRicheAvecPieces.sgids_de(message.recordable.body))
        end
        attrs[:message_category_id] = attrs.delete(:category_id) if attrs.key?(:category_id)
        groupes = params.key?(:group_ids) ? AudienceDuMessage.groupes(current_hub, params[:group_ids]) : nil
        categorie_finale = attrs.key?(:message_category_id) ? MessageCategory.where(bucket: library, id: attrs[:message_category_id]).first : message.recordable.message_category
        restreint = groupes ? groupes.any? : MessageGroupGrant.exists?(recording_id: message.id)
        return render_news_must_be_public if restreint && MySemisto::NouvellesDuMois.categorie?(categorie_finale)

        gagnes = []
        ApplicationRecord.transaction do
          gagnes = AudienceDuMessage.appliquer!(message, groupes) if groupes
          message.recordable.revise!(actor: Current.user, attrs: attrs)
        end
        if gagnes.any?
          PostNotification.call(message, actor: Current.user, kind: "message", mode: "selected", user_ids: gagnes.map(&:id))
        end
        render json: { hub_message: MessageDuCollectif.new(Current.user, library, message.id).as_json }
      rescue ActiveRecord::RecordNotFound
        render_not_found
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "body")
      end

      # POST / DELETE /my/hub_messages/:id/pin : les admins du hub seulement.
      def pin
        message = epinglable!
        return unless message

        message.recordable.pin!(actor: Current.user) unless message.recordable.pinned?
        head :no_content
      rescue ActiveRecord::RecordInvalid
        render_error("pin_cap", :unprocessable_content, max: Message::PIN_CAP)
      end

      def unpin
        message = epinglable!
        return unless message

        message.recordable.unpin! if message.recordable.pinned?
        head :no_content
      end

      # POST /my/hub_messages/import { recording_ids: [...] } : sortir un ou
      # plusieurs messages d'un projet et les ranger dans la section, avec leurs
      # commentaires, leurs lecteurs et leurs abonnés. Tout ou rien.
      def import
        ids = Array(params[:recording_ids].presence || params[:recording_id]).map(&:to_i).uniq
        return render_error("recording_ids_required", :unprocessable_content, field: "recording_ids") if ids.empty?

        sources = Recording.openable_by(Current.user, current_hub)
                           .where(bucket_type: "Project", recordable_type: "Message", id: ids)
                           .where.not(status: "trashed").to_a
        return render_not_found if sources.size != ids.size

        ApplicationRecord.transaction do
          sources.each { |s| s.move_to_hub_messages!(library, actor: Current.user) }
        end
        render json: { items: sources.map { |s| { id: s.id, title: s.title } } }
      rescue ArgumentError => e
        render_error("import_refused", :unprocessable_content, message: e.message)
      rescue Project::ReadOnlyAccess
        render_error("read_only_project", :forbidden)
      end

      private

      def library
        @library ||= Library.ensure_for!(current_hub, creator: Current.user) || raise(ActiveRecord::RecordNotFound)
      end

      def board = @board ||= library.ensure_message_board!(Current.user)

      def epinglable!
        unless MessagesDuCollectif.admin?(Current.user, current_hub)
          render_error("admins_only", :forbidden)
          return nil
        end
        MessageDuCollectif.new(Current.user, library, params[:id]).message
      rescue ActiveRecord::RecordNotFound
        render_not_found
        nil
      end

      def render_news_must_be_public
        render_error("news_must_be_public", :unprocessable_content, field: "group_ids")
      end

      def exiger_membre_actif!
        return if Bibliotheque.membre_actif?(Current.user, current_hub)

        render_error("hub_messages_forbidden", :forbidden)
      end

      def render_acces_refuse
        render_error("hub_messages_forbidden", :forbidden)
      end

      def noter_la_visite(recording)
        RecordingVisit.touch_visit(user: Current.user, recording: recording) if recording
      rescue StandardError
        nil
      end
    end
  end
end
