module Api
  module V1
    # v2 : les Sondages des « Outils d'équipe » en React (`/app/outils/sondages`),
    # dans le hub courant. Les mêmes lectures et la même règle que l'écran v1
    # (l'ancien `PollsController`, retiré) : tout membre du hub lit la liste et la fiche d'un
    # sondage ; clôturer, rouvrir et supprimer restent à l'auteur, aux admins du
    # hub et à la coordination Academy (la lentille `academio`, relue à chaque
    # requête). Ce n'est pas `Academio::PollsController`, réservé à la lentille :
    # l'écran v1 est ouvert à toute l'équipe depuis le 2026-10-27. Tout membre
    # crée un sondage ; le modifier suit la règle des gestes. L'écriture passe
    # par `Poll#apply`, la porte de l'écran v1 et de la lentille.
    class MySondagesController < BaseController
      LignesInvalides = Class.new(StandardError)
      rescue_from LignesInvalides do
        render_error("items_invalid", :unprocessable_content)
      end

      before_action -> { require_scope!(:projecto) }
      before_action :set_poll, only: %i[show edit update close reopen destroy]
      before_action :require_poll_manager, only: %i[edit update close reopen destroy]

      def index
        polls = Current.hub.polls.recent_first.includes(:items).to_a
        counts = PollResponse.where(poll_id: polls.map(&:id)).group(:poll_id).count
        render json: { sondages: {
          compte: I18n.t("polls.count", count: polls.size),
          sous_titre: I18n.t("polls.subtitle"),
          actions: { nouveau: "/app/outils/sondages/nouveau", outils: "/app/outils" },
          sondages: polls.map { |p| resume(p, counts[p.id].to_i) }
        } }
      end

      def show
        render json: { sondage: fiche(@poll) }
      end

      # Le formulaire d'un nouveau sondage (v1 `new`) : sans sorte valable, la
      # page propose d'abord de choisir.
      def new
        kind = Poll::KINDS.include?(params[:kind]) ? params[:kind] : nil
        render json: { formulaire: formulaire(Current.hub.polls.new(kind: kind || "dates"), choisie: kind.present?) }
      end

      def edit
        render json: { formulaire: formulaire(@poll, choisie: true) }
      end

      def create
        poll = Current.hub.polls.new(created_by: Current.user)
        return render_poll_errors(poll) unless poll.apply(poll_params, rows: item_rows, member_ids: member_ids)

        render json: { sondage: fiche(poll), message: I18n.t("flash.polls.created") }, status: :created
      end

      # La sorte ne change pas ici (v1 : `poll_params.except(:kind)`).
      def update
        return render_poll_errors(@poll) unless @poll.apply(poll_params.except(:kind), rows: item_rows, member_ids: member_ids)

        render json: { sondage: fiche(@poll.reload), message: I18n.t("flash.polls.updated") }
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

      def poll_params = params.permit(*Poll::EDITABLE_ATTRIBUTES)

      # `items` absent : les lignes restent telles quelles (comme la lentille).
      # Une ligne qui n'est pas un objet (`items` envoyé en texte, une liste de
      # nombres) est refusée en 422 `items_invalid`, et non en 500.
      def item_rows
        return nil unless params.key?(:items)

        rows = Array(params[:items])
        raise LignesInvalides unless rows.all?(ActionController::Parameters)

        rows.map { |r| r.permit(:id, :date, :start_time, :end_time, :label).to_h.symbolize_keys }
      end

      def member_ids = params.key?(:member_ids) ? Array(params[:member_ids]) : nil

      def render_poll_errors(poll)
        render_error("invalid", :unprocessable_content, messages: poll.errors.full_messages)
      end

      def formulaire(poll, choisie:)
        lignes = poll.items.to_a
        lignes = Array.new(poll.dates? ? 2 : 1) { PollItem.new } if lignes.empty?
        f = "polls.form"
        {
          id: poll.id, sorte: (poll.kind if choisie), sorte_libelle: (I18n.t("polls.kinds.#{poll.kind}") if choisie),
          titre: poll.title.to_s, description: poll.description.to_s, date_limite: poll.closes_on&.iso8601,
          lignes: lignes.map { |i| { id: i.id, date: i.date&.iso8601, debut: i.start_time.to_s, fin: i.end_time.to_s, libelle: i.label.to_s } },
          invites: poll.persisted? ? poll.invitations.pluck(:member_id) : [],
          candidats: Poll.invitable_members(Current.hub).map { |m| { id: m.id, libelle: m.display_name } },
          avertissement: (I18n.t("#{f}.answered_warning") if poll.persisted? && poll.responses.exists?),
          sortes: Poll::KINDS.map { |k| { cle: k, libelle: I18n.t("polls.kinds.#{k}"), aide: I18n.t("polls.kinds_hint.#{k}") } },
          textes: (if choisie
                     k = poll.kind
                     { titre_exemple: I18n.t("#{f}.title_placeholder_#{k}"), lignes: I18n.t("#{f}.items_#{k}"),
                       lignes_aide: I18n.t("#{f}.items_hint_#{k}"), ajouter: I18n.t("#{f}.add_#{k}") }
                   end),
          liens: { retour: poll.persisted? ? "/app/outils/sondages/#{poll.id}" : "/app/outils/sondages", outils: "/app/outils" }
        }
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
        moi = Current.user.member&.id
        {
          id: poll.id, titre: poll.title, sorte: poll.kind, sorte_libelle: I18n.t("polls.kinds.#{poll.kind}"), **etat(poll),
          description: poll.description.presence,
          reponses: responses.size, reponses_libelle: I18n.t("polls.answers_count", count: responses.size),
          echeance: echeance(poll),
          lien_public: public_poll_url(poll.token),
          # Le grand bouton de la fiche : « Répondre » ou « Modifier ma réponse ».
          j_ai_repondu: moi.present? && answered.include?(moi),
          gerable: manager?(poll),
          liens: { modifier: "/app/outils/sondages/#{poll.id}/modifier", outils: "/app/outils" },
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
