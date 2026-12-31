module Api
  module V1
    # v2 : l'Agenda de la couche perso, tous hubs fusionnés (`PersonalAgenda`).
    # `start` et `finish` (AAAA-MM-JJ) bornent la période, 62 jours au plus (366 avec `period=annee`, la vue
    # « Année » : événements seuls, sans les réunions qui reviennent chaque mois ou plus souvent) ;
    # `scope` = « all » (tout le collectif) ou « mine » (je participe ou j'organise) ; `show` =
    # events, tasks ou events_tasks ; `person_id`, `q`, `project_ids[]`, `starred` : les filtres du calendrier v1.
    class AgendaController < BaseController
      def index
        return render_error("invalid_range", :unprocessable_entity) if %i[start end].any? { params[_1].present? && date(params[_1]).nil? }

        start = date(params[:start]) || Date.current.beginning_of_week(:monday)
        finish = date(params[:end]) || (start + 6)
        return render_error("invalid_range", :unprocessable_entity) if finish < start

        year = params[:period].to_s == "year"
        agenda = PersonalAgenda.new(Current.user, start: start, finish: finish, scope: params[:scope].to_s, show: params[:show].to_s,
                                     person_id: params[:person_id].to_s, q: params[:q].to_s,
                                     project_ids: params.permit(project_ids: [])[:project_ids].to_a.first(300), starred: params[:starred].present?,
                                     with_subscriptions: screen_session?,
                                     visio_notes: @current_api_token.scope?(:projecto, Current.hub), year: year, mail_hubs: mail_hubs)
        # Comme l'écran v1 : le choix Événements / Tâches se retient, par personne (jamais depuis l'année, qui l'impose).
        Current.user.remember_view_preference!("general", agenda.show) if !year && PersonalAgenda::SHOWS.include?(params[:show].to_s)
        render json: { agenda: agenda.as_json }
      end

      # Les choix des filtres (personnes de mes hubs, projets que je lis), hors période.
      def filters
        render json: { filters: PersonalAgenda.new(Current.user, start: Date.current, finish: Date.current).filters }
      end

      private

      # Someone who borrows an account does not read its mail; a token only that of its hub.
      def mail_hubs
        return [] if impersonating?

        screen_session? ? Current.user.memberships.includes(:hub).map(&:hub) : [ Current.hub ].select { |hub| @current_api_token.scope?(:mail, hub) }
      end

      def date(value)
        day = Date.iso8601(value.to_s) if value.present?
        day if day && (1900..2200).cover?(day.year) # une année absurde n'atteint pas la base
      rescue Date::Error
        nil
      end
    end
  end
end
