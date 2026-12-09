module Academio
  # Phase 6b.2a — surface de gestion du référentiel « lieux de formation » du hub.
  # Grant-gated (hérite d'InterfaceController, interface_key academio) et hub-scopé :
  # toute lecture/écriture passe par `current_hub.training_locations`, donc aucune
  # fuite inter-hubs (ISC-204). CRUD simple : liste + création + édition + suppression.
  class LocationsController < InterfaceController
    self.interface_key = "academio"

    def index
      return redirige_vers_react # la liste des lieux est en React (`/app/academy/reglages/lieux`)

      @locations = current_hub.training_locations.order(:name)
      @location = current_hub.training_locations.new
    end

    def create
      current_hub.training_locations.create!(location_params)
      redirect_to academio_locations_path, notice: t("flash.training_locations.created")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_locations_path, alert: e.record.errors.full_messages.to_sentence
    end

    # Fiche enrichie d'un lieu (capacité, hébergement, géoloc, type, types compatibles,
    # galerie, site web) — trop riche pour la ligne inline.
    def edit
      @location = current_hub.training_locations.find(params[:id])
      return redirige_vers_react(id: @location.id) # la fiche est en React (`/app/academy/reglages/lieux/:id`)

      @training_types = current_hub.training_types.order(:name)
      # Le COÛT de la suppression, calculé côté serveur : supprimer un lieu DÉTACHE les
      # activités qui s'y tiennent (`dependent: :nullify`). La confirmation doit annoncer
      # ce prix — « 3 activités y sont rattachées et perdront leur lieu » — et non poser
      # une question vide à laquelle personne ne répond « non ».
      @attached_activities = current_hub.projects.active
                                        .where(kind: "academy", is_template: false, training_location_id: @location.id)
                                        .count
    end

    def update
      current_hub.training_locations.find(params[:id]).update!(location_params)
      redirect_to academio_locations_path, notice: t("flash.training_locations.updated")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_locations_path, alert: e.record.errors.full_messages.to_sentence
    end

    def destroy
      current_hub.training_locations.find(params[:id]).destroy
      redirect_to academio_locations_path, notice: t("flash.training_locations.deleted")
    end

    private

    def location_params
      params.require(:training_location).permit(*TrainingLocation::EDITABLE_ATTRIBUTES)
    end
  end
end
