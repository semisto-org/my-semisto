module Api
  module V1
    module Contenu
      # Les gestes de SPINE que l'écran offre sur tout recording et que l'API
      # n'avait pas : clore/rouvrir un fil, abonner un TIERS, le lien public, la
      # liste « À suivre ». Polymorphes par conception, comme leurs pendants web
      # (`recordings#close_comments`, `subscriptions`, `public_links`, `my_tasks`).
      class RecordingGesturesController < BaseController
        # Un lien public ouvre la chose au dehors : ce geste se fait en son nom
        # propre, jamais pendant une prise d'identité (ni l'ouvrir, ni le rouvrir).
        before_action :refuse_impersonation!, only: %i[create_public_link update_public_link]

        # ISC-160 — clore les commentaires : le fil reste lisible, plus personne
        # n'ajoute. La règle vit à la naissance d'un Comment (spine).
        def close_comments
          recording = openable_recordings.find(params[:id])
          recording.close_comments!(by: Current.user)
          render_recording(recording.reload)
        end

        def reopen_comments
          recording = openable_recordings.find(params[:id])
          recording.reopen_comments!(by: Current.user)
          render_recording(recording.reload)
        end

        # #740 — abonner QUELQU'UN (« Ajouter des personnes… » du bloc d'abonnés).
        # La pièce est fermée à qui peut VOIR le recording (`mentionable_users`) :
        # abonner quelqu'un du dehors lui promettrait des notifications vers une
        # page qu'il ne peut pas ouvrir. Idempotent (l'écran bascule ; un script
        # rejoué ne doit pas défaire ce qu'il vient de poser).
        def add_subscriber
          recording = openable_recordings.find(params[:id])
          cible = subscriber_target(recording)
          return render_error("not_a_viewer", :forbidden, user_id: params[:user_id]) unless cible

          recording.subscribe!(cible)
          render json: { subscribed: true, id: recording.id, user_id: cible.id }, status: :created
        end

        def remove_subscriber
          recording = openable_recordings.find(params[:id])
          cible = subscriber_target(recording)
          return render_error("not_a_viewer", :forbidden, user_id: params[:user_id]) unless cible

          recording.subscriptions.where(user: cible).destroy_all
          render json: { subscribed: false, id: recording.id, user_id: cible.id }
        end

        # Basecamp art. 1098 — « Obtenir un lien public » (créé ou repris, activé,
        # « inclure les commentaires » au choix). Résolu dans les recordings
        # VISIBLES et actifs, comme l'écran : le lien rend le contenu lisible
        # hors connexion, on ne le frappe pas sur un projet qu'on ne fait que lire.
        def create_public_link
          recording = visible_recordings.active.find(params[:id])
          # L'écran ne l'offre que pour ce que la page publique sait montrer
          # (`Public::RecordingsController.shareable?`) : l'API pas plus. (Qui ne
          # fait que lire le projet n'atteint pas ce recording : `visible_recordings`
          # est borné aux projets où l'on écrit.)
          return render_error("not_shareable", :unprocessable_content, type: recording.recordable_type) unless Public::RecordingsController.shareable?(recording)

          link = PublicLink.publish!(recording, creator: Current.user, include_comments: params[:include_comments])
          render json: public_link_json(link), status: :created
        end

        # Désactiver (l'URL répond 404) ou réactiver le lien existant.
        def update_public_link
          recording = visible_recordings.find(params[:id])
          link = recording.public_link or return render_error("public_link_not_found", :not_found)
          params.require(:active)
          if bool(params[:active])
            # Rouvrir, c'est republier : même garde qu'à la création.
            return render_error("not_shareable", :unprocessable_content, type: recording.recordable_type) unless Public::RecordingsController.shareable?(recording)

            link.reactivate!
          else
            link.deactivate!
          end
          render json: public_link_json(link.reload)
        end

        # « À suivre » (Up Next) — la flèche ↑ de « Mes tâches ». L'écran bascule
        # (`UpNextItem.toggle!`) ; par jeton, POST pose et DELETE retire, tous
        # deux idempotents — et tous deux passent par la MÊME bascule du modèle,
        # qui tient la position (l'ordre de la liste EST son sens).
        def add_up_next
          recording = visible_recordings.find(params[:id])
          UpNextItem.toggle!(user: Current.user, recording: recording) unless up_next?(recording)
          render json: { up_next: true, id: recording.id }, status: :created
        end

        def remove_up_next
          recording = visible_recordings.find(params[:id])
          UpNextItem.toggle!(user: Current.user, recording: recording) if up_next?(recording)
          render json: { up_next: false, id: recording.id }
        end

        private

        def refuse_impersonation!
          return if performed? || Current.impersonation.nil?

          render_error("impersonation_refused", :forbidden, message: I18n.t("public_links.impersonation_refused"))
        end

        def subscriber_target(recording)
          recording.bucket.mentionable_users.find_by(id: params.require(:user_id))
        end

        def up_next?(recording) = UpNextItem.exists?(user: Current.user, recording: recording)

        def public_link_json(link)
          { public_link: { recording_id: link.recording_id, active: link.active,
                           include_comments: link.include_comments, token: link.token,
                           url: request.base_url + Rails.application.routes.url_helpers.public_recording_path(link.token) } }
        end
      end
    end
  end
end
