module Conceptio
  # F5 (retour d'usage de Michael, 2026-08-12) — « Ce serait pratique de pouvoir
  # paramétrer, dans Conceptio, les calques WalOnMap disponibles. Il y aura
  # sûrement d'autres paramètres par la suite. »
  #
  # D'où un écran de réglages DE LA LENTILLE, sous Conceptio et pas dans les
  # paramètres du hub : c'est là qu'on est quand on s'aperçoit qu'il manque la
  # carte des sols. Il est fait pour grandir — une section aujourd'hui, la place
  # pour les suivantes.
  #
  # Le réglage vaut pour le HUB (une équipe de design partage ses calques), donc
  # il s'écrit par les admins ; tout le monde le lit, parce que savoir POURQUOI
  # une couche n'est pas là vaut mieux qu'un écran interdit.
  class SettingsController < BaseController
    before_action :require_admin, only: :update

    def show
      @layers = WalOnMapLayers::CATALOGUE
      @chosen = WalOnMapLayers.stored(current_hub)
      # Vague devis — la politique commerciale de la lentille (prix, validité,
      # acompte, délai de paiement) se règle sur le même écran.
      @quotes = ConceptioSettings.for(current_hub)
      @issuer = Structure.default_for(current_hub)
      @editable = current_membership&.admin?
    end

    # Une section à la fois : l'écran en porte deux, chaque formulaire n'écrit
    # que la sienne (`section`). Sans ça, enregistrer les calques remettrait la
    # politique de prix à ses défauts.
    def update
      case params[:section]
      when "quotes"
        ConceptioSettings.store!(current_hub, params.fetch(:quotes, {}).to_unsafe_h)
      else
        WalOnMapLayers.store!(current_hub, layers_param)
      end
      redirect_to conceptio_settings_path, notice: t("conceptio.settings.saved"), status: :see_other
    end

    private

    # Deux champs par calque : une case (disponible ou non) et une opacité de
    # départ. Une case décochée n'envoie rien — c'est l'absence qui désactive,
    # sans champ caché à tenir en cohérence. Le nettoyage (clés inconnues,
    # bornes) vit dans WalOnMapLayers, à côté du catalogue qui en décide.
    def layers_param
      enabled = params[:enabled]
      return {} unless enabled.is_a?(ActionController::Parameters)
      enabled.keys.index_with do |key|
        params.dig(:opacity, key).presence || WalOnMapLayers.find(key)&.default_opacity
      end
    end
  end
end
