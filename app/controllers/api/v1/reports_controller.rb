module Api
  module V1
    # Rapports (ISC-39 / art. 1161) par l'API — le miroir exact des écrans
    # /reports : mêmes requêtes (Reports::WorkQuery, ThroughputQuery,
    # FinanceQuery), même visibilité (Recording.visible_to en SQL). L'API ne
    # donne pas plus que l'UI au même utilisateur — et pas moins : c'est la
    # brique qui manquait au CLI (`terranova reports …`).
    class ReportsController < BaseController
      before_action -> { require_scope!(:projecto) }

      # Ce qui arrive à échéance (aujourd'hui inclus). `within_days` borné à
      # l'année : un horizon infini n'est pas un rapport, c'est un dump.
      def upcoming
        within = (params[:within_days].presence&.to_i || 14).clamp(1, 365)
        render json: { horizon_days: within, items: work_query.upcoming(within: within.days).map { |i| item_json(i) } }
      end

      # En retard, groupé par ampleur du retard — l'ordre des clés est celui
      # de l'écran (today, this_week, last_week, older).
      def overdue
        buckets = work_query.overdue_buckets.transform_values { |items| items.map { |i| item_json(i) } }
        render json: { buckets: buckets, total: buckets.values.sum(&:size) }
      end

      def unassigned
        render json: { items: work_query.unassigned.map { |i| item_json(i) } }
      end

      # Le travail assigné à quelqu'un — défaut : le porteur du jeton.
      def assignments
        people = work_query.hub_people
        person = params[:person_id].present? ? people.find_by(id: params[:person_id]) : Current.user
        return render_error("person_not_found", :not_found) if person.nil?

        render json: { person: { id: person.id, name: person.full_name, display_name: person.display_name,
                                 me: person.id == Current.user.id },
                       items: work_query.assigned_to(person).map { |i| item_json(i) } }
      end

      # Travail terminé par jour (débit) — mêmes bornes que l'écran.
      def throughput
        days = (params[:days].presence&.to_i || 30).clamp(7, 365)
        kind = %w[all todo card].include?(params[:kind]) ? params[:kind] : "all"
        series = Reports::ThroughputQuery.new(user: Current.user, hub: current_hub, days: days, kind: kind).series
        render json: { days: days, kind: kind, series: series }
      end

      private

      def work_query = @work_query ||= Reports::WorkQuery.new(user: Current.user, hub: current_hub)

      def item_json(item)
        {
          id: item.recording.id,
          kind: item.kind,
          title: item.title,
          due_on: item.due_on,
          project: { id: item.project.id, name: item.project.name },
          assignees: item.assignees.map { |u| { id: u.id, name: u.full_name, display_name: u.display_name } }
        }
      end
    end
  end
end
