module Api
  module V1
    module Content
      # Les BROUILLONS par jeton, au geste près de l'écran (`DraftsController`) :
      # lister les siens, en enregistrer un (destination retenue, #787), le
      # corriger (catégorie et « qui est prévenu » rejoués, #788), le publier par
      # le SEUL chemin de publication (`Draft#publish!`, celui du job
      # d'échéance), défaire sa programmation, le donner à relire (#789), le jeter.
      #
      # Un brouillon est PERSONNEL : tout se résout dans `Current.user.drafts`
      # du hub du jeton — celui d'un autre est un 404.
      class DraftsController < BaseController
        before_action :set_draft, only: %i[show update destroy publish unschedule share]

        # La forme rendue partout où un brouillon sort de l'API (aussi par les
        # composeurs de messages et de documents quand on y PROGRAMME).
        def self.draft_json(draft)
          {
            id: draft.id, kind: draft.kind, title: draft.title,
            body: draft.body&.to_trix_html.to_s,
            publish_at: draft.publish_at&.iso8601, scheduled: draft.scheduled?,
            destination_id: draft.destination&.id,
            message_category_id: draft.message_category_id,
            notify_mode: draft.notify_mode, notify_user_ids: draft.notify_user_ids,
            shared: draft.shared?, updated_at: draft.updated_at&.iso8601
          }
        end

        # L'éditeur de l'app sait-il relire ce corps sans le dépouiller ? Sinon
        # l'écran le montre en lecture et renvoie vers l'éditeur v1.
        def self.editable_here?(draft) = RichEditor.readable_back?(draft.body)

        # GET /drafts
        def index
          drafts = Current.user.drafts.where(hub: current_hub).order(updated_at: :desc).with_rich_text_body
          render json: { drafts: drafts.map { |d| self.class.draft_json(d) } }
        end

        # GET /drafts/{id} : un de MES brouillons, son corps avec ses fichiers joints
        # (`<action-text-attachment sgid>`) que l'éditeur de l'app garde ou retire.
        def show
          render json: { draft: self.class.draft_json(@draft).merge(body: RichBodyWithAttachments.source_html(@draft.body),
                                                                    hub_id: @draft.hub_id,
                                                                    editable_here: self.class.editable_here?(@draft),
                                                                    destination: destination_json(@draft),
                                                                    time_zone: @draft.hub.timezone) }
        end

        # GET /drafts/shared/{token} : le brouillon donné à relire, en LECTURE SEULE
        # (`drafts#show` de l'écran). Deux verrous : le jeton (QUEL brouillon) et
        # l'accès à son projet de destination (QUI lit), dans le hub de la requête.
        # Un seul refus rendu, 404 : « jeton inconnu » et « pas ton projet » ne se
        # distinguent pas.
        def shared
          draft = Draft.shared_with(params[:token])
          destination = draft&.destination
          raise ActiveRecord::RecordNotFound unless destination && visible_recordings.exists?(id: destination.id)

          render json: { draft: { id: draft.id, kind: draft.kind, title: draft.title.presence,
                                  body_html: draft.body.to_s,
                                  author: draft.user.display_name,
                                  destination: { id: destination.id, title: destination.title,
                                                 project_id: destination.bucket_id, project: destination.bucket.name },
                                  updated_at: draft.updated_at&.iso8601 } }
        end

        # POST /drafts — un brouillon de MESSAGE (le bouton « Enregistrer le
        # brouillon » du composeur de tableau). `message_board_id` le rattache ;
        # `publish_at` le programme. Les brouillons de DOCUMENT naissent par
        # `POST /vaults/{id}/documents` avec `commit_action=draft`.
        def create
          board = (recording_of!("MessageBoard", params[:message_board_id]) if params[:message_board_id].present?)
          draft = Current.user.drafts.new(hub: current_hub, title: params[:title], body: resolved_body(params[:body].to_s),
                                          message_board_recording: board,
                                          publish_at: Draft.publish_time_in(current_hub, params[:publish_at]))
          apply_choices(draft)
          draft.save!
          render json: { draft: self.class.draft_json(draft) }, status: :created
        end

        # PATCH /drafts/{id} — titre, corps, catégorie, « qui est prévenu »,
        # `publish_at` (vide = défaire la programmation), par clé présente.
        def update
          return render_not_editable_here if params.key?(:body) && !screen_may_write?

          @draft.title = params[:title] if params.key?(:title)
          @draft.body = resolved_body(params[:body].to_s, @draft) if params.key?(:body)
          @draft.publish_at = Draft.publish_time_in(current_hub, params[:publish_at]) if params.key?(:publish_at)
          apply_choices(@draft) if params.key?(:message_category_id) || params.key?(:notify)
          @draft.save!
          render json: { draft: self.class.draft_json(@draft) }
        end

        def destroy
          @draft.destroy!
          head :no_content
        end

        # POST /drafts/{id}/publish — la destination doit rester VISIBLE (même
        # garde que l'écran) ; `publish!` rend nil si l'accès au projet s'est
        # perdu entre-temps : le brouillon est désarmé, pas détruit.
        def publish
          return render_error("needs_destination", :unprocessable_content) if @draft.homeless?

          visible_recordings.where(recordable_type: @draft.document? ? "Vault" : "MessageBoard")
                            .find(@draft.destination.id)
          recording = @draft.publish!
          return render_error("destination_gone", :unprocessable_content) if recording.nil?

          render_recording(recording, status: :created)
        end

        # POST /drafts/{id}/unschedule — ISC-159.
        def unschedule
          @draft.update!(publish_at: nil)
          render json: { draft: self.class.draft_json(@draft) }
        end

        # POST /drafts/{id}/share — #789 : le jeton de relecture naît sur un geste
        # explicite de l'auteur. Le lien n'ouvre rien seul : le lecteur doit
        # aussi voir le projet de destination (garde de l'écran `drafts#show`).
        def share
          token = @draft.share!
          render json: { draft: self.class.draft_json(@draft),
                         url: request.base_url + @draft.share_path }
        end

        rescue_from ApiDirectUpload::Refused do |e|
          render_error(e.code, :unprocessable_content, field: "body")
        end

        private

        # L'écran (cookie de session) ne réécrit pas un corps que son éditeur ne
        # sait pas relire : il le montre en lecture. Un client à jeton envoie le
        # HTML qu'il veut, en connaissance de cause (comme `Note#editable_in_app?`).
        def screen_may_write? = !@current_api_token.is_a?(SessionApiToken) || self.class.editable_here?(@draft)

        def render_not_editable_here
          render_error("not_editable_here", :unprocessable_content, id: @draft.id, message: I18n.t("my_bar.drafts_not_editable_here"))
        end

        # Les fichiers du texte : gardés (ceux du brouillon), neufs (envoyés par moi
        # dans ce hub) ou retirés ; un sgid étranger part sans bruit.
        def resolved_body(html, draft = nil)
          RichBodyWithAttachments.resolve(html, user: Current.user, hub: current_hub, existants: RichBodyWithAttachments.sgids_of(draft&.body))
        end

        def destination_json(draft)
          target = draft.destination
          target && { id: target.id, title: target.title, project_id: target.bucket_id, project: target.bucket.name }
        end

        def set_draft
          @draft = Current.user.drafts.where(hub: current_hub).find(params[:id])
        end

        def apply_choices(draft)
          # Clé absente = catégorie gardée (le formulaire web renvoie toujours la sienne).
          category = params.key?(:message_category_id) ? params[:message_category_id] : draft.message_category_id
          draft.apply_composer_choices(category_id: category, notify: params[:notify],
                                       notify_user_ids: params[:notify_user_ids])
        end
      end
    end
  end
end
