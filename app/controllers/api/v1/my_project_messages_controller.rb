module Api
  module V1
    # v2 : l'onglet « Messages » d'un projet (`MessagesDuProjet`). L'app React
    # ne connaît que l'identifiant du projet : il se résout dans SON hub, qui
    # doit être l'un des miens, puis dans `Project.openable_by` de ce hub (la
    # porte de l'écran v1). Un projet d'un hub dont je ne suis pas membre, une
    # session Academy fermée, la corbeille ou un gabarit répondent 404, comme un
    # projet absent. `tableau` (facultatif) choisit l'un des tableaux visibles du
    # projet ; un autre identifiant répond 404.
    class MyProjectMessagesController < BaseController
      include RepriseDeBrouillon
      include NoteVocaleDuCorps

      before_action -> { require_scope!(:projecto) }

      def index
        dans_le_hub_du_projet do |project, hub|
          view = MessagesDuProjet.new(Current.user, project, hub, tableau_id: params[:board], q: params[:q], tri: params[:sort])
          render json: { project_messages: view.as_json }
        rescue MessagesDuProjet::TableauInconnu
          render_not_found
        end
      end

      # La page d'un message (`MessageDuProjet`), par la même porte que l'onglet :
      # un message hors des tableaux visibles du projet, ou à la corbeille, 404.
      def show
        dans_le_hub_du_projet do |project, hub|
          view = MessageDuProjet.new(Current.user, project, hub, params[:id])
          noter_la_visite(view.message)
          render json: { project_message: view.as_json }
        end
      rescue ActiveRecord::RecordNotFound
        # Un message rangé depuis dans les Discussions du collectif : l'ancien lien
        # dit où il est (l'écran y mène), pour qui peut l'y lire.
        moved = message_range_dans_le_collectif
        return render_error("moved_to_hub_messages", :not_found, hub_message_id: moved.id) if moved

        render_not_found
      end

      # « Nouveau message » (`messages#new` en v1) : le tableau, ses catégories,
      # les abonnés que « prévenir » touchera et les personnes à choisir. Un
      # projet en lecture seule répond 403 `read_only_project`, comme l'écriture.
      def new
        dans_le_hub_du_projet do |project, hub|
          composer = MessageComposer.new(Current.user, project, hub, board_id: params[:board_id])
          json = composer.as_json
          # `draft_id` : rouvrir MON brouillon de ce tableau (`RepriseDeBrouillon`).
          draft = brouillon_repris(hub, "message", composer.board)
          json = json.merge(draft: brouillon_json(draft)) if draft
          render json: { message_composer: json }
        rescue MessageComposer::NotWritable
          render_read_only_project
        end
      end

      # Publier (`messages#create`), enregistrer le brouillon (`drafts#create`)
      # ou programmer (`commit_action=schedule`), par les MÊMES gestes au modèle
      # que l'écran : `Message.post!` (catégorie gardée, « qui est prévenu »,
      # nouvelle du mois) et le brouillon qui retient tableau, catégorie et choix.
      def create
        dans_le_hub_du_projet do |project, hub|
          composer = MessageComposer.new(Current.user, project, hub, board_id: params[:board_id])
          draft = brouillon_repris(hub, "message", composer.board)
          next reprendre_brouillon(draft, hub, publie: :message, destination: composer.board) if draft

          resoudre_les_fichiers_du_corps(hub)
          # Une note vocale ne survit qu'à la publication directe (le brouillon n'a
          # que titre et corps, comme en v1) : on le dit au lieu de la perdre.
          note = note_vocale_demandee(hub)
          action = params[:commit_action].presence || "publish"
          next render_error("voice_note_publish_only", :unprocessable_content, field: "voice_note") if note && action != "publish"

          case action
          when "publish" then publish(composer, note)
          when "draft" then save_draft(composer, hub, publish_at: nil)
          when "schedule"
            publish_at = Draft.publish_time_in(hub, params[:publish_at])
            next render_error("publish_at_required", :unprocessable_content) if publish_at.nil?
            next render_error("publish_at_past", :unprocessable_content) if publish_at <= Time.current

            save_draft(composer, hub, publish_at: publish_at)
          else
            render_error("invalid", :unprocessable_content, field: "commit_action")
          end
        rescue MessageComposer::NotWritable
          render_read_only_project
        rescue Message::CategoryReserved
          render_error("category_reserved", :forbidden)
        rescue NoteVocaleDuCorps::Refusee => e
          render_error(e.code, :unprocessable_content, field: "voice_note")
        rescue ActiveRecord::RecordInvalid => e
          refus_de_validation_de_la_note(e)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end
      end

      # Corriger un message (`messages#update`) : la même garde que l'écran
      # (`Message#editable_by?`, l'auteur ou un admin du hub), puis `revise!`.
      # Seules les clés présentes bougent.
      def update
        dans_le_hub_du_projet do |project, hub|
          view = MessageDuProjet.new(Current.user, project, hub, params[:id])
          message = view.message
          next render_error("not_editable", :forbidden) unless message.recordable.editable_by?(Current.user)
          next render_error("title_required", :unprocessable_content) if params.key?(:title) && params[:title].blank?
          # Un corps dont une pièce n'est pas un fichier (un contenu de l'éditeur
          # v1) ne se réécrit que dans la v1 : refusé, comme l'écran.
          next render_error("body_not_editable", :unprocessable_content) if params.key?(:body) && !view.body_editable?

          note = note_vocale_demandee(hub)
          attrs = params.permit(:title, :body, :category_id).to_h
          if attrs.key?("body")
            # Les fichiers joints : gardés, neufs (envoi direct) ou retirés.
            attrs["body"] = CorpsRicheAvecPieces.resoudre(attrs["body"], user: Current.user, hub: hub,
                                                          existants: CorpsRicheAvecPieces.sgids_de(message.recordable.body))
          end
          attrs[:message_category_id] = attrs.delete(:category_id) if attrs.key?(:category_id)
          # Comme la v1 : une nouvelle note remplace l'ancienne (has_one) et gagne sur
          # « Retirer » ; « Retirer » seul la purge.
          # Tout ou rien : une note que le modèle refuse ne laisse pas la correction à moitié faite.
          ApplicationRecord.transaction do
            message.recordable.revise!(actor: Current.user, attrs: attrs) do
              if note
                message.recordable.update!(voice_note: note)
              elsif retirer_la_note_vocale?
                message.recordable.voice_note.purge_later
              end
            end
          end
          render json: { project_message: MessageDuProjet.new(Current.user, project, hub, message.id).as_json }
        rescue Message::CategoryReserved
          render_error("category_reserved", :forbidden)
        rescue NoteVocaleDuCorps::Refusee => e
          render_error(e.code, :unprocessable_content, field: "voice_note")
        rescue ActiveRecord::RecordInvalid => e
          refus_de_validation_de_la_note(e)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end
      end

      # Épingler / désépingler (`messages#pin`). Le plafond de dix par tableau
      # est une validation du modèle : on le dit en 422 `pin_cap`.
      def pin
        dans_le_hub_du_projet do |project, hub|
          message = MessageDuProjet.new(Current.user, project, hub, params[:id]).message
          message.recordable.pin!(actor: Current.user) unless message.recordable.pinned?
          head :no_content
        rescue ActiveRecord::RecordInvalid
          render_error("pin_cap", :unprocessable_content, max: Message::PIN_CAP)
        end
      end

      def unpin
        dans_le_hub_du_projet do |project, hub|
          message = MessageDuProjet.new(Current.user, project, hub, params[:id]).message
          message.recordable.unpin! if message.recordable.pinned?
          head :no_content
        end
      end

      private

      # Les fichiers d'un texte neuf : seuls ceux que j'ai envoyés moi-même dans ce
      # hub s'attachent ; tout sgid étranger est retiré.
      def resoudre_les_fichiers_du_corps(hub)
        return unless params[:body].is_a?(String)

        params[:body] = CorpsRicheAvecPieces.resoudre(params[:body], user: Current.user, hub: hub)
      end

      def publish(composer, note = nil)
        return render_error("title_required", :unprocessable_content) if params[:title].blank?

        # Tout ou rien : une note que le modèle refuse ne laisse pas un message publié.
        recording = ApplicationRecord.transaction do
          Message.post!(composer.board, creator: Current.user, title: params[:title], body: params[:body].to_s,
                                        category_id: params[:category_id], notify: params[:notify],
                                        notify_user_ids: params[:notify_user_ids]) do |rec|
            rec.recordable.update!(voice_note: note) if note
          end
        end
        render json: { message: { id: recording.id } }, status: :created
      end

      # Un brouillon n'appartient qu'à son auteur ; sa destination est le tableau,
      # et ses choix (catégorie revalidée, mode de notification) sont rejoués à
      # la publication, comme `drafts#create` (#787/#788).
      def save_draft(composer, hub, publish_at:)
        return render_error("body_required", :unprocessable_content) if Nokogiri::HTML5.fragment(params[:body].to_s).text.strip.empty?

        draft = Current.user.drafts.new(hub: hub, kind: "message", message_board_recording: composer.board,
                                        title: params[:title], body: params[:body], publish_at: publish_at)
        draft.apply_composer_choices(category_id: params[:category_id], notify: params[:notify],
                                     notify_user_ids: params[:notify_user_ids])
        draft.save!
        render json: { draft: { id: draft.id, publish_at: draft.publish_at&.iso8601 } }, status: :created
      end

      # Comme `messages#show` (`note_visit`) : ouvrir le message compte comme une
      # visite. Une trace de confort n'échoue jamais la lecture.
      def noter_la_visite(message)
        RecordingVisit.touch_visit(user: Current.user, recording: message)
      rescue StandardError
        nil
      end

      def message_range_dans_le_collectif
        recording = Recording.find_by(id: params[:id], bucket_type: "Library", recordable_type: "Message")
        return nil unless recording

        hub = Current.user.memberships.find_by(hub_id: recording.bucket.hub_id)&.hub
        return nil unless hub

        Recording.visible_to(Current.user, hub).where.not(status: "trashed").find_by(id: recording.id)
      end

      def dans_le_hub_du_projet
        project = Project.find(params[:project_id])
        hub = Current.user.memberships.find_by(hub_id: project.hub_id)&.hub
        raise ActiveRecord::RecordNotFound unless hub

        Current.set(hub: hub) do
          # Le scope se juge dans le hub du PROJET, pas seulement dans celui du jeton.
          next render_error("insufficient_scope", :forbidden, required: "projecto") unless @current_api_token.scope?(:projecto, hub)

          yield Project.openable_by(Current.user, hub).where(is_template: false).find(project.id), hub
        end
      end
    end
  end
end
