module Api
  module V1
    module Academio
      # Academy (2026-10-22) — les SONDAGES, jumeaux de `::Academio::PollsController`.
      # Même garde (grant `academio`), même porte d'écriture (`Poll#apply`) :
      # `items` est la liste ordonnée des créneaux (`date`, `start_time`,
      # `end_time`) ou des questions (`label`) — une ligne absente est retirée
      # avec ses réponses, une ligne gardée porte son `id`. `member_ids` remplace
      # les invités. `GET /{id}` rend le tableau des réponses et le décompte.
      class PollsController < BaseController
        LignesInvalides = Class.new(StandardError)
        rescue_from LignesInvalides do
          render_error("items_invalid", :unprocessable_content)
        end

        def index
          polls = Current.hub.polls.recent_first.includes(:items)
          counts = PollResponse.where(poll_id: polls.map(&:id)).group(:poll_id).count
          render json: { polls: polls.map { |p| summary(p).merge(responses_count: counts[p.id].to_i) } }
        end

        def show
          render json: { poll: detail(find_poll) }
        end

        def create
          poll = Current.hub.polls.new(created_by: Current.user)
          return render_poll_errors(poll) unless poll.apply(poll_params, rows: item_rows, member_ids: member_ids)

          render json: { poll: detail(poll) }, status: :created
        end

        def update
          poll = find_poll
          return render_poll_errors(poll) unless poll.apply(poll_params.except(:kind), rows: item_rows, member_ids: member_ids)

          render json: { poll: detail(poll.reload) }
        end

        def destroy
          find_poll.destroy!
          head :no_content
        end

        def close
          poll = find_poll
          poll.close!
          render json: { poll: summary(poll) }
        end

        def reopen
          poll = find_poll
          poll.reopen!
          render json: { poll: summary(poll) }
        end

        private

        def find_poll = Current.hub.polls.find(params[:id])

        def poll_params = params.permit(*Poll::EDITABLE_ATTRIBUTES)

        # `items` absent : les lignes restent telles quelles.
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

        def summary(poll)
          {
            id: poll.id, kind: poll.kind, title: poll.title, description: poll.description,
            status: poll.open? ? "open" : "closed", closes_on: poll.closes_on, closed_at: poll.closed_at,
            public_url: public_poll_url(poll.token), created_at: poll.created_at
          }
        end

        def detail(poll)
          responses = poll.responses.includes(:answers).to_a
          answered = responses.filter_map(&:member_id)
          summary(poll).merge(
            items: poll.items.map { |i| { id: i.id, position: i.position, date: i.date, start_time: i.start_time.presence, end_time: i.end_time.presence, label: i.label.presence } },
            tally: (poll.dates? ? poll.tally : nil),
            best_item_ids: (poll.dates? ? poll.best_item_ids : nil),
            responses: responses.map do |r|
              { id: r.id, name: r.name, member_id: r.member_id, updated_at: r.updated_at,
                answers: r.answers.map { |a| { item_id: a.poll_item_id, choice: a.choice, text: a.text.presence } } }
            end,
            invited: poll.invited_members.map { |m| { member_id: m.id, name: m.display_name, answered: answered.include?(m.id) } }
          )
        end
      end
    end
  end
end
