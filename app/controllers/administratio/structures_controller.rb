# Administratio — gestion des STRUCTURES JURIDIQUES du hub (2026-07-23) :
# lister, ajouter, modifier (nom, n° d'entreprise, régime TVA, défaut). Pas de
# suppression tant que des pièces y sont rattachées (restrict côté modèle).
class Administratio::StructuresController < Administratio::BaseController
  before_action :set_structure, only: %i[update destroy]

  def index
    @structures = current_hub.structures.ordered.includes(:hub)
    @counts = {
      expenses: current_hub.expenses.group(:structure_id).count,
      revenues: current_hub.revenues.group(:structure_id).count
    }
    @new_structure = current_hub.structures.new(vat_regime: "normal")
  end

  def create
    current_hub.structures.create!(structure_params.merge(position: current_hub.structures.count))
    redirect_to administratio_structures_path, notice: t("flash.administratio_structures.created")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to administratio_structures_path, alert: e.record.errors.full_messages.to_sentence
  end

  def update
    @structure.update!(structure_params)
    redirect_to administratio_structures_path, notice: t("flash.administratio_structures.updated")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to administratio_structures_path, alert: e.record.errors.full_messages.to_sentence
  end

  def destroy
    if @structure.destroy
      redirect_to administratio_structures_path, notice: t("flash.administratio_structures.deleted")
    else
      redirect_to administratio_structures_path, alert: @structure.errors.full_messages.to_sentence
    end
  end

  private

  def set_structure
    @structure = current_hub.structures.find(params[:id])
  end

  def structure_params
    params.require(:structure).permit(:name, :enterprise_number, :vat_regime, :default,
                                      # Vague devis — l'identité commerciale qui
                                      # s'imprime sur un document (réponse 8).
                                      :address, :email, :phone, :iban, :website, :terms_url,
                                      :next_invoice_number, :recommand_company_id)
  end
end
