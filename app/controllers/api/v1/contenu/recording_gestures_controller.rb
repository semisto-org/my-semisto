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

        # Ce que le ••• de la v1 offre sur CET élément, à cette personne : un seul
        # prédicat par geste, lu aux mêmes sources que l'écran (`movable?`,
        # `copyable?`, `spotlightable_by?`, `Public::RecordingsController.shareable?`),
        # les projets de destination (ceux où elle écrit, le QG en tête), le lien
        # public et l'historique. Sans écriture dans le projet, aucun geste n'est
        # offert : l'historique, lui, reste lisible, comme le fil de la v1.
        def gestures
          recording = openable_recordings.find(params[:id])
          # Le Playbook : une page non publiée ne se lit pas (historique compris).
          return unless garde_lecture_du_playbook(recording)

          bucket = recording.bucket
          writable = bucket.present? && bucket.writable_by?(Current.user)
          # Hors projet (bibliothèque, tâches du collectif), « Déplacer vers un autre projet » n'est pas offert.
          movable = writable && bucket.is_a?(Project) && recording.status == "active" && recording.movable?
          link = writable ? recording.public_link : nil
          render json: {
            recording_id: recording.id,
            writable: writable,
            movable: movable,
            copyable: movable && recording.copyable?,
            # « Ranger dans la Bibliothèque » : un dossier, document, fichier ou lien
            # du coffre d'un projet, pour un membre actif qui écrit dans ce projet.
            library_movable: writable && recording.status == "active" && recording.movable_to_library? &&
              Bibliotheque.membre_actif?(Current.user, bucket.hub),
            spotlightable: recording.spotlightable_by?(Current.user),
            spotlighted: recording.spotlighted?,
            # Retirer la mise en avant reste possible sur un élément archivé
            # (`spotlightable_by?` exige « actif », pas ce retrait).
            unspotlightable: recording.spotlighted? && recording.spotlight_manageable_by?(Current.user),
            shareable: writable && recording.status == "active" && Current.impersonation.nil? && Public::RecordingsController.shareable?(recording),
            minutes_only: recording.recordable_type == "ScheduleEntry",
            # Le « Signet » de la barre de la v1 : mon marque-page sur cet élément. Il reste
            # offert en lecture seule (la seule trace que la v1 tolère sur un projet qu'on lit).
            bookmarked: recording.bookmarked?(Current.user),
            public_link: link && public_link_json(link)[:public_link],
            destinations: movable ? gesture_destinations(recording) : [],
            events: gesture_events(recording),
            # « Prévenus » de la v1 : qui a reçu une notification pour cet élément.
            # Réservé à qui peut écrire (la v1 n'affiche pas les abonnés en lecture seule).
            notified: writable ? recording.notified_users.map(&:display_name) : nil
          }
        end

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
          return render_error("always_notified", :forbidden, user_id: cible.id) if recording.always_notified?(cible)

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

        def gesture_destinations(recording)
          Project.accessible_to(Current.user, Current.hub).where.not(id: recording.bucket_id).order(:name)
                 .map { |p| { id: p.id, name: p.name, hq: p.hq? } }
                 .sort_by { |d| d[:hq] ? 0 : 1 }
        end

        def gesture_events(recording)
          # Sans « commented » : le commentaire est déjà dans le fil (`Recording#thread`).
          Event.where(target_type: "Recording", target_id: recording.id).where.not(action: "commented")
               .order(created_at: :desc).limit(100).includes(:actor)
               .map { |e| { id: e.id, action: e.action, actor: e.actor&.full_name, created_at: e.created_at } }
        end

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
