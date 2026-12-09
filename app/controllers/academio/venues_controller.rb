module Academio
  # Refonte, étape 6 (2026-10-16) — PERSONNES › Lieux : les lieux de formation
  # du hub avec leur historique (sessions à venir, passées, la prochaine). Le
  # lieu lui-même se règle dans Réglages › Lieux ; ici, on le lit.
  class VenuesController < InterfaceController
    self.interface_key = "academio"

    include Academio::ContactsDirectory

    def index
      return redirige_vers_react # les lieux de l'annuaire sont en React (`/app/academy/annuaire/lieux`)

      @venues = current_hub.training_locations.order(:name).to_a
      @sessions_by_venue = accessible_projects.where(kind: "academy", is_template: false, status: %w[active archived])
                                              .where(training_location_id: @venues.map(&:id))
                                              .includes(:training_type).to_a
                                              .then { |sessions| Project.preload_academy_session_bounds(sessions) }
                                              .group_by(&:training_location_id)
    end
  end
end
