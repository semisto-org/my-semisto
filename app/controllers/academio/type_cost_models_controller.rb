module Academio
  # LE MODÈLE DE COÛTS d'un type d'activité (2026-11-04, choix de Michael) : les
  # coûts habituels d'une session de ce type, qui pré-remplissent le calcul du
  # prix de chaque nouvelle session. Même garde que la fiche du type : le grant
  # `academio`.
  class TypeCostModelsController < InterfaceController
    self.interface_key = "academio"

    def update
      type = current_hub.training_types.find(params[:type_id])
      type.save_cost_model!(params.require(:price_estimate).permit(:participants, :margin_percent, :practiced_price_euros, lines: %i[kind label per quantity unit_euros]))
      # La fiche React porte le modèle sous `#modele-couts` ; la page v1 (notes que l'éditeur ne garde pas) sous `#price-calculator`.
      anchor = RichEditor.readable_back_with_attachments?(type.notes) ? "modele-couts" : "price-calculator"
      redirect_to edit_academio_type_path(type, retour: params[:retour].presence, anchor: anchor),
                  notice: t("price_estimate.flash.model_saved")
    end
  end
end
