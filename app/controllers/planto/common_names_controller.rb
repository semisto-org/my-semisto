# Phase 7 — ajout / retrait d'un nom vernaculaire sur une fiche (genre, espèce
# ou variété). Cible polymorphe résolue depuis les params. Turbo Stream : la
# liste se met à jour sans quitter la fiche. Grant-gaté comme toute écriture.
class Planto::CommonNamesController < Planto::BaseController
  before_action :require_planto_grant!

  TARGETS = { "Plant::Genus" => Plant::Genus, "Plant::Species" => Plant::Species,
              "Plant::Variety" => Plant::Variety }.freeze

  def create
    target = find_target
    return head :not_found unless target

    @common_name = target.common_names.build(common_name_params)
    if @common_name.save
      Event.create!(actor: Current.user, target: target, action: "planto.updated",
                    details: { field: "common_name" })
      respond_to do |format|
        format.turbo_stream { @target = target }
        format.html { redirect_to record_path(target) }
      end
    else
      redirect_to record_path(target), alert: @common_name.errors.full_messages.to_sentence
    end
  end

  def destroy
    @common_name = Plant::CommonName.find(params[:id])
    target = @common_name.target
    @common_name.destroy
    respond_to do |format|
      format.turbo_stream { @target = target }
      format.html { redirect_to record_path(target) }
    end
  end

  private

  def find_target
    klass = TARGETS[params.dig(:common_name, :target_type)]
    klass&.find_by(id: params.dig(:common_name, :target_id))
  end

  def common_name_params
    params.require(:common_name).permit(:name, :language)
  end

  def record_path(target)
    case target
    when Plant::Genus   then planto_genera_path(target)
    when Plant::Species then planto_species_path(target)
    when Plant::Variety then planto_variety_path(target)
    end
  end
  helper_method :record_path
end
