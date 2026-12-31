module Api
  module V1
    module Content
      # Les réglages PERSONNELS de contenu par jeton (`MutesController`,
      # `BoostNotificationsController`, `NotesController`) : faire taire une
      # personne (« Shhh », ISC-44), les boosts groupés toutes les 3 h
      # (ISC-189), et « Mes notes », le pad personnel du hub.
      #
      # Rien ici n'écrit sur un projet : comme `Api::V1::MyController`, ces
      # portes n'exigent pas le scope `projecto` — elles héritent de la base
      # API (jeton + hub), pas du socle du domaine.
      class PreferencesController < Api::V1::BaseController
        # POST /mutes — `muted_id`, un membre du hub ; jamais soi-même.
        def mute
          muted = current_hub.users.find(params.require(:muted_id))
          return render_error("cannot_mute_self", :unprocessable_content) if muted == Current.user

          Current.user.mutes.find_or_create_by!(muted: muted)
          render json: { muted: true, user_id: muted.id }, status: :created
        end

        # DELETE /mutes/{id} — `id` est celui de la personne rendue muette.
        def unmute
          Current.user.mutes.where(muted_id: params[:id]).destroy_all
          render json: { muted: false, user_id: params[:id].to_i }
        end

        # #1447 — POST|DELETE /channel_mutes — `kind` (campfire|ping) et `id`
        # (le recording du salon, ou la conversation). Même portée que l'écran :
        # un salon visible, une conversation où l'on participe.
        def mute_channel
          ChannelMute.mute!(Current.user, requested_channel)
          render json: { muted: true, kind: params[:kind], id: params[:id].to_i }, status: :created
        end

        def unmute_channel
          ChannelMute.unmute!(Current.user, requested_channel)
          render json: { muted: false, kind: params[:kind], id: params[:id].to_i }
        end

        # POST|DELETE /thread_unfollows — « Ne plus suivre ce fil » (2026-10-28) :
        # `kind` et `id` désignent le canal comme pour /channel_mutes,
        # `message_id` un message du fil (sa racine est retenue).
        def unfollow_thread
          root = requested_thread
          ThreadUnfollow.unfollow!(Current.user, root)
          render json: { following: false, kind: params[:kind], id: params[:id].to_i, thread_root_id: root.id }, status: :created
        end

        def follow_thread
          root = requested_thread
          ThreadUnfollow.follow!(Current.user, root)
          render json: { following: true, kind: params[:kind], id: params[:id].to_i, thread_root_id: root.id }
        end

        # POST|DELETE /my/boost_notifications
        def enable_boost_notifications
          Current.user.enable_boost_notifications!
          render json: { boost_notifications: true }, status: :created
        end

        def disable_boost_notifications
          Current.user.disable_boost_notifications!
          render json: { boost_notifications: false }
        end

        # GET|PUT /my/notes. Depuis le 2026-11-04, plusieurs notes en onglets :
        # `note` reste le premier onglet (`Note.pad_for`), `tabs` les liste tous,
        # et PUT vise un onglet par `id` (le premier sans lui).
        def notes
          tabs = Note.tabs_for(Current.user, current_hub)
          render json: notes_json(tabs.first).merge(tabs: tabs.map { |tab| tab_json(tab) })
        end

        def update_notes
          pad = if params[:id].present?
            Note.where(user: Current.user, hub: current_hub).find(params[:id])
          else
            Note.pad_for(Current.user, current_hub)
          end
          return render_not_editable_here(pad) unless screen_may_write?(pad)

          pad.update!(body: note_body(pad, params.require(:body)))
          render json: notes_json(pad)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end

        # Les onglets, comme les gestes v1 de `NotesController` (create, update,
        # destroy, move) : toujours parmi MES notes de CE hub (une autre est un
        # 404). La dernière note ne se supprime pas : le carnet a toujours un
        # onglet.
        def create_note_tab
          title = params[:title].to_s.squish.first(Note::TITLE_MAX).presence || I18n.t("my_bar.notes_new_tab")
          render json: notes_json(Note.add_tab!(Current.user, current_hub, title: title)), status: :created
        end

        def update_note_tab
          note = my_note
          attrs = {}
          if params.key?(:title)
            title = params[:title].to_s.squish.first(Note::TITLE_MAX)
            return render_error("title_blank", :unprocessable_content, message: I18n.t("my_bar.notes_title_blank")) if title.blank?

            attrs[:title] = title
          end
          if params.key?(:body)
            return render_not_editable_here(note) unless screen_may_write?(note)

            attrs[:body] = note_body(note, params[:body].to_s)
          end
          note.update!(attrs) if attrs.any?
          render json: notes_json(note)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end

        def destroy_note_tab
          note = my_note
          unless my_notes.where.not(id: note.id).exists?
            return render_error("last_note", :unprocessable_content, message: I18n.t("my_bar.notes_last"))
          end

          note.destroy!
          render json: { tabs: my_tabs_json }
        end

        def move_note_tab
          my_note.move_to!(params.require(:position))
          render json: { tabs: my_tabs_json }
        end

        private

        def my_notes = Note.where(user: Current.user, hub: current_hub)

        # L'écran v2 (le cookie de session) ne réécrit pas une note qu'il ne
        # sait pas reprendre (`Note#editable_in_app?`) : il la montre en lecture,
        # et ce refus est le filet si un onglet ancien tentait quand même. Un
        # client à jeton envoie le HTML qu'il veut, en connaissance de cause.
        def screen_may_write?(note) = !@current_api_token.is_a?(SessionApiToken) || note.editable_in_app?

        def render_not_editable_here(note)
          render_error("not_editable_here", :unprocessable_content, id: note.id, message: I18n.t("my_bar.notes_not_editable_here"))
        end

        # Le texte d'une note avec ses fichiers joints : gardés (leur sgid, qui doit
        # être celui de CETTE note), neufs (un envoi direct à moi dans ce hub) ou
        # retirés. Écran et jeton passent par ce tri : un sgid étranger est retiré.
        def note_body(note, html)
          RichBodyWithAttachments.resolve(html, user: Current.user, hub: current_hub, existants: RichBodyWithAttachments.sgids_of(note.body))
        end

        def my_note = my_notes.find(params[:id])
        def my_tabs_json = Note.tabs_for(Current.user, current_hub).map { |tab| tab_json(tab) }

        def requested_channel
          case params.require(:kind)
          when "ping" then PingConversation.for_participant(Current.user, current_hub).find(params.require(:id))
          when "campfire" then visible_recordings.where(recordable_type: "Campfire").find(params.require(:id)).recordable
          else raise ActionController::BadRequest, "kind"
          end
        end

        def requested_thread
          channel = requested_channel
          messages = channel.is_a?(PingConversation) ? channel.ping_messages : channel.lines
          messages.find(params.require(:message_id)).thread_root
        end

        def notes_json(pad)
          { note: tab_json(pad) }
        end

        # Le corps passé au même assainisseur qu'ActionText, jamais brut : il
        # peut porter un `<script>`, un `onerror` ou un lien `javascript:`
        # écrit par un autre client de l'API (même règle que la Marketplace).
        def tab_json(pad)
          editable = pad.editable_in_app?
          { id: pad.id, title: pad.display_title, position: pad.position,
            body: (editable ? RichBodyWithAttachments.source_html(pad.body, avance: true) : note_html(pad)), updated_at: pad.updated_at&.iso8601,
            # Un contenu que l'éditeur de l'app ne sait pas garder (alignement,
            # langage d'un bloc de code, pièce qui n'est pas un fichier…) : l'app
            # le montre en lecture (le rendu ActionText, assaini).
            editable_here: editable,
            html: (pad.body.to_s unless editable) }
        end

        def note_html(pad)
          content = pad.body&.body
          content ? ApplicationController.helpers.sanitize_action_text_content(content).to_s : ""
        end
      end
    end
  end
end
