module MySemisto
  # P.2 — Pépinière (côté portail membre) : CATALOGUE en TABLEAU + FICHE PLANTE.
  #   index → catalogue cross-hub (réseau des pépinières Semisto) en TABLEAU dense
  #           par usage (bon de commande — 400 plantes), recherche + chips dispo en
  #           accélérateurs CLIENT.
  #   plant → détail d'une plante (variété-sinon-espèce). Chemin PRINCIPAL = MODALE
  #           (requête Turbo Frame `ms-nursery-modal`) ; la navigation DIRECTE
  #           /nursery/plants/:id sert la PAGE complète (URL propre, partageable).
  #           404 (jamais 403) si la plante n'est pas au catalogue.
  class NurseryController < BaseController
    before_action :require_asbl_member!
    MODAL_FRAME = "ms-nursery-modal".freeze

    def index
      @catalog = MySemisto::NurseryCatalog.for(current_member)
      @active_order = helpers.active_nursery_order(current_member)
      @cart = Nursery::Cart.for(current_member)
      @cart_quantities = @cart.quantities_by_batch
    end

    def plant
      @group = MySemisto::NurseryCatalog.for(current_member).plant(params[:id], params[:variety_id])
      raise ActiveRecord::RecordNotFound if @group.nil?

      @cart = Nursery::Cart.for(current_member)
      @cart_quantities = @cart.quantities_by_batch

      # Requête Turbo Frame de la modale → coquille dialog (sans layout) ; sinon la
      # PAGE complète (rendu implicite de plant.html.erb).
      render "plant_modal", layout: false if modal_frame_request?
    end

    private

    def modal_frame_request?
      request.headers["Turbo-Frame"] == MODAL_FRAME
    end
  end
end
