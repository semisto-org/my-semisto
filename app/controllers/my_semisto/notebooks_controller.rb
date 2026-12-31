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
  class NotebooksController < BaseController
    before_action :require_asbl_member!
    before_action :set_notebook, only: %i[show document cover thank]

    def index
      # Le dépôt du manuscrit d'une proposition se fait dans l'écran React (`Carnets.tsx`, usage
      # `notebook_manuscript`, ouvert à la session du portail) : la page redirige toujours.
      return if redirects_to_react_unless_former

      @notebooks = Notebook.visible_to(current_member).recent_first
                       .includes(:authors, :rich_text_description).with_attached_pdf.to_a
      @manager = notebooks_manager?
      # Phase 2 — ses propositions qui ne sont pas (ou plus) en ligne, et le
      # nombre de demandes ouvertes.
      @proposals = Notebook.proposed_by_member(current_member).drafts.with_attached_manuscript.limit(20).to_a
      # L'atelier, pour l'équipe éditoriale : combien de propositions attendent
      # un geste de l'équipe (relecture ou mise en forme).
      workshop_hubs = NotebookTeamMember.workshop_hub_ids(current_member)
      @workshop_count = workshop_hubs.any? ? Notebook.where(hub_id: workshop_hubs).in_stage(Notebook::Editorial::REVIEW_STAGES + Notebook::Editorial::DESIGN_STAGES).count : nil
      @open_requests_count = NotebookRequest.visible_to(current_member).unresolved.count
    end

    def show
      return if redirects_to_react(id: @notebook.id)

      @notebook.record_read!(current_member) unless impersonating?
      set_thanks
    end

    # « Remercier Patrick » : 0,1 Semos du lecteur vers les auteurs (`NotebookThank`).
    def thank
      back = my_semisto_path("/notebooks/#{@notebook.id}") + "#merci"
      return redirect_to(back, alert: t("carnets.impersonation_refused")) if impersonating?

      NotebookThank.thank!(@notebook, current_member)
      redirect_to back, notice: t("carnets.thanks.flash.sent")
    rescue NotebookThank::Refused, Semos::Ledger::Error => e
      redirect_to back, alert: e.message
    end

    # Ouvrir cette adresse dans un onglet (une NAVIGATION, pas une requête de
    # la liseuse) ramène à la liseuse : le PDF ne s'affiche que dessiné par elle.
    # `no-store` : le navigateur ne le garde pas en cache.
    def document
      return redirect_to(my_semisto_path("/notebooks/#{@notebook.id}")) if request.headers["Sec-Fetch-Dest"] == "document"

      response.headers["Cache-Control"] = "no-store"
      send_data @notebook.pdf.download, type: "application/pdf", disposition: "inline"
    end

    # La couverture passe par ici et non par une adresse ActiveStorage : celle
    # d'une représentation porte l'identifiant signé du PDF lui-même, qui
    # suffirait à en reconstruire le lien de téléchargement.
    def cover
      return head(:not_found) unless @notebook.cover_available?

      preview = @notebook.pdf.representation(Notebook::COVER_VARIANT).processed
      expires_in 1.day, public: false
      send_data preview.download, type: preview.content_type, disposition: "inline"
    end

    private

    # Le pied de la liseuse : qui remercier, et si c'est déjà fait.
    def set_thanks
      others = @notebook.authors.reject { _1.id == current_member.id }
      @thank_authors = others.any? ? NotebookThank.recipients(@notebook, current_member) : nil
      @thank_others = others
      @thanked = @notebook.thanks.find_by(member: current_member)
      @wallet_active = SemosAccount.wallet_of(current_member)&.active?
      @thanks_count = @notebook.thanks.count
    end

    def set_notebook
      @notebook = Notebook.visible_to(current_member).find_by(id: params[:id])
      head :not_found unless @notebook
    end

    # Le lien « Gérer les carnets » : pour un admin d'un hub du membre, hors
    # prise d'identité (l'admin qui se met dans la peau d'un membre voit ce que
    # ce membre voit).
    def notebooks_manager?
      return false if impersonating?
      user = current_member.user
      user.present? && user.memberships.where(role: "admin").exists?
    end
  end
end
