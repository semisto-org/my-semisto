module Api
  module V1
    # v2 : les Sondages des « Outils d'équipe » en React (`/app/outils/sondages`),
    # dans le hub courant. Les mêmes lectures et la même règle que l'écran v1
    # (`::PollsController`) : tout membre du hub lit la liste et la fiche d'un
    # sondage ; clôturer, rouvrir et supprimer restent à l'auteur, aux admins du
    # hub et à la coordination Academy (la lentille `academio`, relue à chaque
    # requête). Ce n'est pas `Academio::PollsController`, réservé à la lentille :
    # l'écran v1 est ouvert à toute l'équipe depuis le 2026-10-27. Créer et
    # modifier restent des liens vers les formulaires v1.
    class MySondagesController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :set_poll, only: %i[show close reopen destroy]
      before_action :require_poll_manager, only: %i[close reopen destroy]

      def index
        polls = Current.hub.polls.recent_first.includes(:items).to_a
        counts = PollResponse.where(poll_id: polls.map(&:id)).group(:poll_id).count
        render json: { sondages: {
          compte: I18n.t("polls.count", count: polls.size),
          actions: { nouveau: new_poll_path, outils: team_tools_path },
          sondages: polls.map { |p| resume(p, counts[p.id].to_i) }
        } }
      end

      def show
        render json: { sondage: fiche(@poll) }
      end

      def close
        @poll.close!
        render json: { sondage: fiche(@poll), message: I18n.t("flash.polls.closed") }
      end

      def reopen
        @poll.reopen!
        render json: { sondage: fiche(@poll), message: I18n.t("flash.polls.reopened") }
      end

      def destroy
        @poll.destroy!
        render json: { message: I18n.t("flash.polls.deleted", title: @poll.title) }
      end

      private

      def set_poll
        @poll = Current.hub.polls.find(params[:id])
      end

      def membership = @membership ||= Current.user.memberships.find_by(hub_id: Current.hub.id)

      # v1 `PollsController#poll_manager?`, la lentille lue sur le jeton (qui
      # l'intersecte avec le grant réel) : jamais plus que l'écran.
      def manager?(poll)
        poll.created_by_id == Current.user.id || membership&.admin? || @current_api_token.scope?(:academio, Current.hub)
      end

      def require_poll_manager
        return if manager?(@poll)

        render_error("poll_managers_only", :forbidden, message: I18n.t("flash.polls.managers_only"))
      end

      def etat(poll) = { ouvert: poll.open?, etat_libelle: I18n.t("polls.states.#{poll.open? ? "open" : "closed"}") }

      def resume(poll, reponses)
        lignes = I18n.t(poll.dates? ? "polls.dates_count" : "polls.questions_count", count: poll.items.size)
        {
          id: poll.id, titre: poll.title, sorte: poll.kind, sorte_libelle: I18n.t("polls.kinds.#{poll.kind}"), **etat(poll),
          lignes_libelle: lignes,
          jusqu_au: (I18n.t("polls.until", date: I18n.l(poll.closes_on, format: :short)) if poll.closes_on && poll.open?),
          reponses: reponses, reponses_libelle: I18n.t("polls.answers_count", count: reponses),
          url: "/app/outils/sondages/#{poll.id}"
        }
      end

      def fiche(poll)
        responses = poll.responses.includes(:answers).to_a
        answered = responses.filter_map(&:member_id)
        {
          id: poll.id, titre: poll.title, sorte: poll.kind, sorte_libelle: I18n.t("polls.kinds.#{poll.kind}"), **etat(poll),
          description: poll.description.presence,
          reponses: responses.size, reponses_libelle: I18n.t("polls.answers_count", count: responses.size),
          echeance: echeance(poll),
          lien_public: public_poll_url(poll.token),
          gerable: manager?(poll),
          liens: { modifier: edit_poll_path(poll), outils: team_tools_path },
          suppression: { titre: I18n.t("polls.delete_heading", title: poll.title), impact: I18n.t("polls.delete_impact", count: responses.size) },
          dates: (tableau(poll, responses) if poll.dates?),
          questions: (questions(poll, responses) if poll.questions?),
          invites: poll.invited_members.order(Arel.sql("lower(coalesce(members.name, members.email))")).map do |m|
            { id: m.id, nom: m.display_name, a_repondu: answered.include?(m.id) }
          end
        }
      end

      def echeance(poll)
        return unless poll.closes_on

        I18n.t(poll.open? ? "polls.until" : "polls.closed_on", date: I18n.l(poll.closes_on, format: :long))
      end

      # Le tableau Doodle (v1 `polls/_dates_table`) : une colonne par créneau,
      # avec son décompte et « En tête », une ligne par personne. Une case sans
      # réponse compte comme « non », comme en v1.
      def tableau(poll, responses)
        tally = poll.tally
        best = poll.best_item_ids(tally)
        items = poll.items.to_a
        {
          colonnes: items.map do |i|
            c = tally[i.id] || {}
            { id: i.id, jour: I18n.l(i.date, format: "%a"), date: I18n.l(i.date, format: "%-d %b"), heures: i.time_range.presence,
              en_tete: best.include?(i.id), oui: c["yes"].to_i, peut_etre: c["maybe"].to_i }
          end,
          lignes: responses.map do |r|
            { id: r.id, nom: r.name, choix: items.map { |i| r.answer_for(i)&.choice || "no" } }
          end
        }
      end

      # v1 `polls/_questions_answers` : question par question, les réponses écrites.
      def questions(poll, responses)
        poll.items.map do |i|
          ecrites = responses.filter_map do |r|
            texte = r.answer_for(i)&.text
            { id: r.id, nom: r.name, texte: texte } if texte.present?
          end
          { id: i.id, libelle: i.label, reponses: ecrites }
        end
      end
    end
  end
end
