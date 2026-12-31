module Api
  module V1
    # v2 : écrire le Playbook du hub courant, ce que font les écrans v1
    # `PlaybookChaptersController` (create, edit, update, deplacer),
    # `PlaybookCoauthorsController`, `PlaybookPagesController` (new, create,
    # edit, update, deplacer), la corbeille (`PlaybookController#corbeille`) et
    # les gestes de la spine sur un chapitre ou une page (`recordings#trash`,
    # `#restore`). Un jeton doit porter `projecto`.
    #
    # Les droits sont ceux de la v1 (`PlaybookAccess`, `playbook_guard`) :
    # - pas lecteur du Playbook du hub : 404 ;
    # - chapitres, co-auteurs, ordre des chapitres, corbeille et restauration :
    #   admin du hub (403 `admins_only` sinon) ;
    # - nouvelle page : admin ou co-auteur du chapitre (404 sinon, comme la v1) ;
    # - modifier, ordonner, supprimer une page : admin ou co-auteur (403
    #   `forbidden` sinon) ; une page qu'on ne peut pas lire reste un 404.
    # Tout geste d'écriture est refusé en prise d'identité (403
    # `impersonation_refused`) : on écrit le manuel de l'équipe en son nom.
    class MyPlaybookEditionController < BaseController
      before_action -> { require_scope!(:projecto) }
      rescue_from ApiDirectUpload::Refused do |e|
        render_error(e.code, :unprocessable_content, field: "body")
      end
      before_action :require_reader!
      before_action :refuse_impersonation!, unless: -> { request.get? }
      before_action :require_manager!, only: %i[create_chapter edit_chapter update_chapter move_chapter trash_chapter add_coauthor remove_coauthor trash restore]
      before_action :load_chapter, only: %i[edit_chapter update_chapter move_chapter trash_chapter add_coauthor remove_coauthor new_page create_page]
      before_action :require_chapter_writer!, only: %i[new_page create_page]
      before_action :load_page, only: %i[edit_page update_page move_page trash_page]

      # Chapitres (admins du hub)

      def create_chapter
        title = params[:title].to_s.strip
        return required_title if title.blank?

        recording = PlaybookChapter.compose!(hub: current_hub, creator: Current.user, title: title, description: texte(:description))
        render json: { playbook_chapter: vue.chapitre(recording), notice: I18n.t("playbook.flash.chapitre_cree") }, status: :created
      end

      def edit_chapter
        render json: { playbook_chapter_edit: edition.chapitre(@chapter) }
      end

      def update_chapter
        title = params[:title]
        return required_title if !title.nil? && title.to_s.strip.blank?

        require_readable_body!("description_not_editable", "description", params.key?(:description), @chapter.recordable.description)
        @chapter.update!(title: title.to_s.strip) unless title.nil?
        @chapter.recordable.update!(description: resolved_body(params[:description], @chapter.recordable.description)) if params.key?(:description)
        @chapter.record_event!(actor: Current.user, action: "updated")
        render json: { playbook_chapter: vue.chapitre(@chapter.reload), notice: I18n.t("playbook.flash.chapitre_modifie") }
      end

      # Monter ou descendre un chapitre d'un cran.
      def move_chapter
        direction = action_direction or return
        PlaybookOrder.deplacer!(Playbook.chapitres(current_hub).to_a, @chapter, direction)
        render json: { playbook_chapter_edit: edition.chapitre(@chapter), notice: I18n.t("playbook.flash.deplace") }
      end

      def trash_chapter
        @chapter.trash!
        render json: { notice: I18n.t("playbook.flash.chapitre_supprime"), lien: "/app/playbook" }
      end

      def add_coauthor
        user = current_hub.users.where(kind: "human").find_by(id: params[:user_id])
        return render_error("invalid", :unprocessable_content, message: I18n.t("playbook.flash.coauteur_inconnu")) unless user

        @chapter.recordable.coauthorships.find_or_create_by!(user: user) { _1.granted_by = Current.user }
        render json: { playbook_chapter_edit: edition.chapitre(@chapter), notice: I18n.t("playbook.flash.coauteur_ajoute", nom: user.display_name) }
      end

      def remove_coauthor
        @chapter.recordable.coauthorships.where(user_id: params[:user_id]).destroy_all
        render json: { playbook_chapter_edit: edition.chapitre(@chapter), notice: I18n.t("playbook.flash.coauteur_retire") }
      end

      # Pages (admins et co-auteurs du chapitre)

      def new_page
        render json: { playbook_page_new: edition.new_page(@chapter) }
      end

      def create_page
        title = params[:title].to_s.strip
        return required_title if title.blank?
        settings = page_settings or return

        recording = PlaybookPage.compose!(@chapter, creator: Current.user, title: title, body: texte(:body),
                                                    status: settings[:status] || "draft", key_page: settings[:key_page] || false,
                                                    review_on: settings[:review_on], author_ids: edition.chosen_authors(params[:author_ids]))
        render json: { lien: "/app/playbook/pages/#{recording.id}", notice: I18n.t("playbook.flash.page_creee") }, status: :created
      end

      def edit_page
        render json: { playbook_page_edit: edition.page(@page) }
      end

      def update_page
        title = params[:title]
        return required_title if !title.nil? && title.to_s.strip.blank?
        settings = page_settings or return

        page = @page.recordable
        require_readable_body!("body_not_editable", "body", params.key?(:body), page.body)
        page.revised!(author: Current.user, title: title&.to_s&.strip, body: params.key?(:body) ? resolved_body(params[:body], page.body) : nil, **settings)
        page.set_authors!(edition.chosen_authors(params[:author_ids])) if params.key?(:author_ids)
        render json: { lien: "/app/playbook/pages/#{@page.id}", notice: I18n.t("playbook.flash.page_modifiee") }
      end

      # Monter ou descendre une page d'un cran dans son chapitre.
      def move_page
        direction = action_direction or return
        chapter = @page.parent
        PlaybookOrder.deplacer!(chapter.recordable.page_recordings.to_a, @page, direction)
        render json: { playbook_chapter: vue.chapitre(chapter), notice: I18n.t("playbook.flash.deplace") }
      end

      def trash_page
        chapter = @page.parent
        @page.trash!
        render json: { notice: I18n.t("playbook.flash.page_supprimee"), lien: "/app/playbook/chapters/#{chapter.id}" }
      end

      # La corbeille (admins du hub)

      def trash
        render json: { playbook_trash: edition.corbeille }
      end

      def restore
        recording = Playbook.recordings(current_hub, %w[PlaybookPage PlaybookChapter]).where(status: "trashed").find_by(id: params[:id])
        return render_not_found unless recording

        recording.restore_with_children!
        render json: { playbook_trash: edition.corbeille, notice: I18n.t("playbook.flash.restaure", titre: recording.title) }
      end

      private

      def vue = PlaybookView.new(Current.user, current_hub)
      def edition = @edition ||= PlaybookEdition.new(Current.user, current_hub)
      def lecteur = @lecteur ||= PlaybookView.new(Current.user, current_hub)

      def require_reader!
        return if performed?
        render_not_found unless current_hub && lecteur.lecteur?
      end

      def require_manager!
        return if performed? || lecteur.gestionnaire?
        render_error("admins_only", :forbidden, message: I18n.t("playbook.flash.admins_only"))
      end

      def load_chapter
        return if performed?
        @chapter = lecteur.recording_chapter(params[:id])
        render_not_found unless @chapter
      end

      # Comme la v1 (`editable_chapter!`) : écrire dans un chapitre qu'on ne
      # tient pas, c'est un chapitre qui n'existe pas.
      def require_chapter_writer!
        return if performed?
        render_not_found unless @chapter.recordable.editable_by?(Current.user)
      end

      def load_page
        return if performed?
        @page = lecteur.page_recording(params[:id])
        return render_not_found unless @page
        render_error("forbidden", :forbidden) unless @page.recordable.editable_by?(Current.user)
      end

      def refuse_impersonation!
        return if performed? || Current.impersonation.nil?
        render_error("impersonation_refused", :forbidden, message: I18n.t("playbook.impersonation_refused_ecriture"))
      end

      def required_title
        render_error("title_required", :unprocessable_content, field: "title", message: I18n.t("playbook.flash.titre_requis"))
      end

      def texte(key)
        value = params[key]
        value.is_a?(String) && value.present? ? resolved_body(value, nil) : nil
      end

      # Les pièces d'un texte du Playbook : gardées (déjà dans `existant`), neuves (envoi
      # direct, `signed-id` de cette personne dans ce hub) ou retirées. Un sgid étranger
      # ne s'attache jamais.
      def resolved_body(html, existing)
        RichBodyWithAttachments.resolve(html.to_s, user: Current.user, hub: current_hub, existants: RichBodyWithAttachments.sgids_of(existing))
      end

      def action_direction
        direction = { "up" => "haut", "down" => "bas" }[params[:direction].to_s]
        render_error("invalid", :unprocessable_content, field: "direction") unless direction
        direction
      end

      # Statut, page clé, date de révision : seulement ceux reçus ; une valeur
      # hors liste ou une date illisible est refusée (422), rien n'est écrit.
      def page_settings
        settings = {}
        if params.key?(:status)
          unless PlaybookPage::STATUSES.include?(params[:status].to_s)
            render_error("invalid", :unprocessable_content, field: "status")
            return nil
          end
          settings[:status] = params[:status].to_s
        end
        settings[:key_page] = ActiveModel::Type::Boolean.new.cast(params[:key_page]) || false if params.key?(:key_page)
        if params.key?(:review_on)
          raw = params[:review_on].to_s
          date = raw.blank? ? nil : (Date.iso8601(raw) rescue :illisible)
          if date == :illisible
            render_error("invalid", :unprocessable_content, field: "review_on", message: I18n.t("playbook.flash.date_illisible"))
            return nil
          end
          settings[:review_on] = date
        end
        settings
      end
    end
  end
end
