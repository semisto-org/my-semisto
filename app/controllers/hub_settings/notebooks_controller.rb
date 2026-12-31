module HubSettings
  # 2026-10-23 — LES CARNETS du hub, dans Réglages : les admins déposent le PDF,
  # le titrent, le décrivent, nomment ses auteurs (des membres de Semisto) et le
  # mettent en ligne. Les membres les lisent dans My Semisto (`/my/notebooks`).
  #   index            → les brouillons, puis les carnets en ligne, avec leurs
  #                      lectures (ouvertures, lecteurs, dernière lecture).
  #   show             → qui a lu ce carnet, combien de fois, quand.
  #   new/create       → déposer un carnet (brouillon, ou en ligne d'emblée).
  #   edit/update      → le retoucher ; un nouveau PDF remplace l'ancien.
  #   publish/unpublish → le mettre en ligne, le retirer.
  #   decline          → décliner la proposition d'un membre, avec un mot pour
  #                      lui (phase 2) ; il est prévenu par email.
  #   destroy          → le supprimer avec son PDF.
  class NotebooksController < BaseController
    before_action :set_notebook, only: %i[show edit update destroy publish unpublish decline]
    before_action :set_candidates, only: %i[new create edit update]

    def index
      redirects_to_react
    end

    # L'écran React des carnets (`/app/hub/settings/notebooks`) ouvre sur place le formulaire, le dépôt du PDF, les
    # auteurs et les lecteurs : « Nouveau », « Modifier » et les lecteurs d'un carnet y redirigent, après la garde admin
    # et la recherche du carnet dans le hub. « Modifier » reste servi pour un descriptif que l'éditeur ne sait pas garder.
    def show
      redirects_to_react
    end

    def new
      redirects_to_react
    end

    def create
      @notebook = current_hub.notebooks.new(created_by: Current.user)
      if @notebook.apply(notebook_params, pdf: params.dig(:notebook, :pdf), author_ids: author_ids, publish: publish_param)
        redirect_to hub_settings_notebooks_path, notice: t("carnets.admin.flash.#{@notebook.published? ? "published" : "created"}")
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      redirects_to_react if RichEditor.readable_back_with_attachments?(@notebook.description)
    end

    def update
      if @notebook.apply(notebook_params, pdf: params.dig(:notebook, :pdf), author_ids: author_ids)
        redirect_to hub_settings_notebooks_path, notice: t("carnets.admin.flash.updated")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def publish
      @notebook.publish!
      redirect_to hub_settings_notebooks_path, notice: t("carnets.admin.flash.published")
    rescue ActiveRecord::RecordInvalid
      # Une proposition sans carnet mis en forme : c'est l'atelier qui la publie.
      redirect_to hub_settings_notebooks_path, alert: @notebook.errors.full_messages.to_sentence
    end

    def unpublish
      @notebook.unpublish!
      redirect_to hub_settings_notebooks_path, notice: t("carnets.admin.flash.unpublished")
    end

    def decline
      @notebook.decline!(params[:decline_note])
      redirect_to hub_settings_notebooks_path, notice: t("carnets.admin.flash.declined")
    rescue Notebook::Editorial::StepRefused
      redirect_to hub_settings_notebooks_path, alert: t("carnets.workshop.flash.stale")
    end

    def destroy
      @notebook.destroy!
      redirect_to hub_settings_notebooks_path, notice: t("carnets.admin.flash.deleted")
    end

    private

    def set_notebook
      @notebook = current_hub.notebooks.find(params[:id])
    end

    def set_candidates
      @candidates = Notebook.author_candidates(current_hub)
    end

    def notebook_params
      params.fetch(:notebook, {}).permit(*Notebook::EDITABLE_ATTRIBUTES)
    end

    # Le champ caché vide du sélecteur garantit la clé : la vider retire tous les
    # auteurs. Absente (formulaire tronqué), on n'y touche pas.
    def author_ids
      params.dig(:notebook, :author_ids) ? Array(params[:notebook][:author_ids]) : nil
    end

    # « Mettre en ligne » ou « Enregistrer le brouillon » : deux boutons, un formulaire.
    def publish_param = params[:publish].present?
  end
end
