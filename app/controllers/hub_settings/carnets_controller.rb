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
  class CarnetsController < BaseController
    before_action :set_carnet, only: %i[show edit update destroy publish unpublish decline]
    before_action :set_candidates, only: %i[new create edit update]

    def index
      return redirige_vers_react
      all = current_hub.carnets.recent_first.includes(:authors, :proposed_by, :rich_text_description).with_attached_pdf.to_a
      @proposals = all.select(&:pending_proposal?)
      @declined = all.select(&:declined?)
      @carnets = all - @proposals - @declined
      @stats = Carnet.read_stats(@carnets)
      @open_requests_count = current_hub.carnet_requests.unresolved.count
    end

    # L'écran React des carnets (`/app/hub/reglages/notebooks`) ouvre sur place le formulaire, le dépôt du PDF, les
    # auteurs et les lecteurs : « Nouveau », « Modifier » et les lecteurs d'un carnet y redirigent, après la garde admin
    # et la recherche du carnet dans le hub. « Modifier » reste servi pour un descriptif que l'éditeur ne sait pas garder.
    def show
      return if redirige_vers_react

      @readers = @carnet.readers_summary
    end

    def new
      return if redirige_vers_react

      @carnet = current_hub.carnets.new
    end

    def create
      @carnet = current_hub.carnets.new(created_by: Current.user)
      if @carnet.apply(carnet_params, pdf: params.dig(:carnet, :pdf), author_ids: author_ids, publish: publish_param)
        redirect_to hub_settings_carnets_path, notice: t("carnets.admin.flash.#{@carnet.published? ? "published" : "created"}")
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
      redirige_vers_react if EditeurRiche.relisible_avec_pieces?(@carnet.description)
    end

    def update
      if @carnet.apply(carnet_params, pdf: params.dig(:carnet, :pdf), author_ids: author_ids)
        redirect_to hub_settings_carnets_path, notice: t("carnets.admin.flash.updated")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def publish
      @carnet.publish!
      redirect_to hub_settings_carnets_path, notice: t("carnets.admin.flash.published")
    rescue ActiveRecord::RecordInvalid
      # Une proposition sans carnet mis en forme : c'est l'atelier qui la publie.
      redirect_to hub_settings_carnets_path, alert: @carnet.errors.full_messages.to_sentence
    end

    def unpublish
      @carnet.unpublish!
      redirect_to hub_settings_carnets_path, notice: t("carnets.admin.flash.unpublished")
    end

    def decline
      @carnet.decline!(params[:decline_note])
      redirect_to hub_settings_carnets_path, notice: t("carnets.admin.flash.declined")
    rescue Carnet::Editorial::StepRefused
      redirect_to hub_settings_carnets_path, alert: t("carnets.workshop.flash.stale")
    end

    def destroy
      @carnet.destroy!
      redirect_to hub_settings_carnets_path, notice: t("carnets.admin.flash.deleted")
    end

    private

    def set_carnet
      @carnet = current_hub.carnets.find(params[:id])
    end

    def set_candidates
      @candidates = Carnet.author_candidates(current_hub)
    end

    def carnet_params
      params.fetch(:carnet, {}).permit(*Carnet::EDITABLE_ATTRIBUTES)
    end

    # Le champ caché vide du sélecteur garantit la clé : la vider retire tous les
    # auteurs. Absente (formulaire tronqué), on n'y touche pas.
    def author_ids
      params.dig(:carnet, :author_ids) ? Array(params[:carnet][:author_ids]) : nil
    end

    # « Mettre en ligne » ou « Enregistrer le brouillon » : deux boutons, un formulaire.
    def publish_param = params[:publish].present?
  end
end
