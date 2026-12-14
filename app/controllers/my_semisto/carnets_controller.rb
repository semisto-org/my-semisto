module MySemisto
  # 2026-10-23 — LES CARNETS : les documents PDF écrits par des membres de
  # Semisto, mis en ligne par les admins (Réglages du hub › Carnets). Tout
  # membre de l'association les LIT dans la liseuse ; il ne les télécharge pas
  # (Michael, 2026-10-23). Un brouillon n'est jamais servi, et un membre ne
  # voit que les carnets des hubs où il adhère.
  #   index    → la liste.
  #   show     → la liseuse ; chaque ouverture compte une lecture.
  #   document → les octets du PDF, pour la liseuse seulement.
  #   cover    → la couverture des cartes : la première page, en image.
  class CarnetsController < BaseController
    before_action :require_asbl_member!
    before_action :set_carnet, only: %i[show document cover thank]

    def index
      # Le dépôt du manuscrit d'une proposition se fait dans l'écran React (`Carnets.tsx`, usage
      # `notebook_manuscript`, ouvert à la session du portail) : la page redirige toujours.
      return if redirige_vers_react_sauf_ancienne

      @carnets = Carnet.visible_to(current_member).recent_first
                       .includes(:authors, :rich_text_description).with_attached_pdf.to_a
      @manager = carnets_manager?
      # Phase 2 — ses propositions qui ne sont pas (ou plus) en ligne, et le
      # nombre de demandes ouvertes.
      @proposals = Carnet.proposed_by_member(current_member).drafts.with_attached_manuscript.limit(20).to_a
      # L'atelier, pour l'équipe éditoriale : combien de propositions attendent
      # un geste de l'équipe (relecture ou mise en forme).
      workshop_hubs = CarnetTeamMember.workshop_hub_ids(current_member)
      @workshop_count = workshop_hubs.any? ? Carnet.where(hub_id: workshop_hubs).in_stage(Carnet::Editorial::REVIEW_STAGES + Carnet::Editorial::DESIGN_STAGES).count : nil
      @open_requests_count = CarnetRequest.visible_to(current_member).unresolved.count
    end

    def show
      return if redirige_vers_react(id: @carnet.id)

      @carnet.record_read!(current_member) unless impersonating?
      set_thanks
    end

    # « Remercier Patrick » : 0,1 Semos du lecteur vers les auteurs (`CarnetThank`).
    def thank
      back = my_semisto_path("/notebooks/#{@carnet.id}") + "#merci"
      return redirect_to(back, alert: t("carnets.impersonation_refused")) if impersonating?

      CarnetThank.thank!(@carnet, current_member)
      redirect_to back, notice: t("carnets.thanks.flash.sent")
    rescue CarnetThank::Refused, Semos::Ledger::Error => e
      redirect_to back, alert: e.message
    end

    # Ouvrir cette adresse dans un onglet (une NAVIGATION, pas une requête de
    # la liseuse) ramène à la liseuse : le PDF ne s'affiche que dessiné par elle.
    # `no-store` : le navigateur ne le garde pas en cache.
    def document
      return redirect_to(my_semisto_path("/notebooks/#{@carnet.id}")) if request.headers["Sec-Fetch-Dest"] == "document"

      response.headers["Cache-Control"] = "no-store"
      send_data @carnet.pdf.download, type: "application/pdf", disposition: "inline"
    end

    # La couverture passe par ici et non par une adresse ActiveStorage : celle
    # d'une représentation porte l'identifiant signé du PDF lui-même, qui
    # suffirait à en reconstruire le lien de téléchargement.
    def cover
      return head(:not_found) unless @carnet.cover_available?

      preview = @carnet.pdf.representation(Carnet::COVER_VARIANT).processed
      expires_in 1.day, public: false
      send_data preview.download, type: preview.content_type, disposition: "inline"
    end

    private

    # Le pied de la liseuse : qui remercier, et si c'est déjà fait.
    def set_thanks
      others = @carnet.authors.reject { _1.id == current_member.id }
      @thank_authors = others.any? ? CarnetThank.recipients(@carnet, current_member) : nil
      @thank_others = others
      @thanked = @carnet.thanks.find_by(member: current_member)
      @wallet_active = SemosAccount.wallet_of(current_member)&.active?
      @thanks_count = @carnet.thanks.count
    end

    def set_carnet
      @carnet = Carnet.visible_to(current_member).find_by(id: params[:id])
      head :not_found unless @carnet
    end

    # Le lien « Gérer les carnets » : pour un admin d'un hub du membre, hors
    # prise d'identité (l'admin qui se met dans la peau d'un membre voit ce que
    # ce membre voit).
    def carnets_manager?
      return false if impersonating?
      user = current_member.user
      user.present? && user.memberships.where(role: "admin").exists?
    end
  end
end
