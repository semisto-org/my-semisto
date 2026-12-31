module Api
  module V1
    module Content
      # Le tableau de messages par jeton, au geste près de l'écran
      # (`MessagesController`) : publier (catégorie, références, « qui est
      # prévenu »), programmer, corriger (garde auteur/admin), épingler.
      class MessagesController < BaseController
        # POST /message_boards/{id}/messages — `commit_action=schedule` +
        # `publish_at` enregistre un brouillon PROGRAMMÉ (ISC-159/#787), comme le
        # bouton « Programmer » ; sinon le message est publié tout de suite.
        def create
          board = recording_of!("MessageBoard", params[:message_board_id])
          if params[:commit_action] == "schedule"
            publish_at = Draft.publish_time_in(Current.hub, params[:publish_at])
            return render_error("publish_at_required", :unprocessable_content) if publish_at.nil?

            draft = Draft.compose!(user: Current.user, hub: Current.hub, kind: "message", destination: board,
                                   title: params[:title], body: params[:body], publish_at: publish_at,
                                   notify: params[:notify], notify_user_ids: params[:notify_user_ids])
            return render json: { draft: DraftsController.draft_json(draft) }, status: :created
          end

          recording = Message.post!(board, creator: Current.user, title: params[:title], body: params[:body],
                                           category_id: params[:message_category_id],
                                           notify: params[:notify], notify_user_ids: params[:notify_user_ids])
          render_recording(recording, status: :created)
        rescue Message::CategoryReserved
          render_error("news_admins_only", :forbidden)
        end

        # PATCH /messages/{id} — #793 : son auteur, ou un admin du hub, sur le
        # MÊME prédicat que l'écran (`Message#editable_by?`).
        def update
          recording = recording_of!("Message", params[:id])
          unless recording.recordable.editable_by?(Current.user)
            return render_error("not_editable", :forbidden, type: recording.recordable_type)
          end

          recording.recordable.revised!(actor: Current.user, attrs: present_keys(:title, :body, :message_category_id))
          render_recording(recording.reload)
        rescue Message::CategoryReserved
          render_error("news_admins_only", :forbidden)
        end

        # ISC-14 — épingler (≤ 10 par tableau, plafond AU MODÈLE) et désépingler.
        # L'écran bascule ; par jeton, POST pose et DELETE retire (idempotents).
        def pin
          recording = recording_of!("Message", params[:id])
          recording.recordable.pin!(actor: Current.user) unless recording.recordable.pinned?
          render_recording(recording.reload, status: :created)
        rescue ActiveRecord::RecordInvalid
          render_error("pin_cap", :unprocessable_content, cap: Message::PIN_CAP)
        end

        def unpin
          recording = recording_of!("Message", params[:id])
          recording.recordable.unpin! if recording.recordable.pinned?
          render_recording(recording.reload)
        end
      end
    end
  end
end
