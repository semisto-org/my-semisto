module Api
  module V1
    # v2 : « Mes tâches » pour l'app web, tous hubs fusionnés (`MesTaches`).
    # Les GESTES (cocher, « ma journée », rappels) restent ceux de la spine :
    # PATCH /recordings/:id, POST|DELETE /recordings/:id/up_next,
    # PATCH /my/reminders/:id, avec le hub de la ligne en X-Hub-Id.
    class MyTasksController < BaseController
      def index
        render json: { my_tasks: MesTaches.new(Current.user).ouvertes.merge(date: Date.current.iso8601, hubs: hubs) }
      end

      def completed
        render json: { my_tasks: MesTaches.new(Current.user).terminees.merge(hubs: hubs) }
      end

      def delegated
        taches = MesTaches.new(Current.user)
        render json: { my_tasks: { groupes: taches.confiees, terminees: taches.confiees_terminees, date: Date.current.iso8601, hubs: hubs } }
      end

      private

      def hubs = MesTaches.new(Current.user).hubs.map { |h| { id: h.id, name: h.name } }
    end
  end
end
