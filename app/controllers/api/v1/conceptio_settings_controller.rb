module Api
  module V1
    # Parité interface ↔ API — LES RÉGLAGES DE LA LENTILLE CONCEPTIO (F5) : les
    # calques WalOnMap offerts au hub, et la politique commerciale des devis.
    # Jumeau de `Conceptio::SettingsController#update` : le réglage vaut pour le
    # HUB, donc il s'écrit par ses admins — et l'écran vit derrière le grant de
    # la lentille, d'où le scope `conceptio`. Le nettoyage (clés inconnues,
    # bornes) vit dans `WalOnMapLayers.store!` et `ConceptioSettings.store!`.
    #
    # Une section à la fois, comme à l'écran : enregistrer les calques ne remet
    # pas la politique de prix à ses défauts.
    #   · `section=layers`, `layers: { "<clé du catalogue>" => opacité }` — une
    #     clé absente désactive le calque ;
    #   · `section=quotes`, `quotes: { validity_days:, deposit_percent:, … }`.
    class ConceptioSettingsController < BaseController
      before_action -> { require_scope!(:conceptio) }
      before_action :require_api_admin!

      SECTIONS = %w[layers quotes].freeze

      def update
        section = params.require(:section).to_s
        unless SECTIONS.include?(section)
          return render_error("section_unknown", :unprocessable_content, section: section, known: SECTIONS)
        end

        if section == "quotes"
          ConceptioSettings.store!(Current.hub, hash_param(:quotes))
        else
          WalOnMapLayers.store!(Current.hub, hash_param(:layers))
        end
        render json: { settings: { layers: WalOnMapLayers.stored(Current.hub),
                                   quotes: ConceptioSettings.for(Current.hub) } }
      end

      private

      def hash_param(key)
        raw = params[key]
        raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h.stringify_keys : {}
      end
    end
  end
end
