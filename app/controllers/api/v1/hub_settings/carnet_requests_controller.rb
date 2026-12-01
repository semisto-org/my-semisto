module Api
  module V1
    module HubSettings
      # 2026-10-23 — Carnets, phase 2 : les DEMANDES de sujets par l'API, miroir
      # de `::HubSettings::CarnetRequestsController` (admins du hub). Les membres
      # les posent et votent dans My Semisto (session Member), que l'API ne sert pas.
      class CarnetRequestsController < BaseController
        def index
          open = current_hub.carnet_requests.unresolved.by_votes.includes(:member, :rich_text_description).to_a
          resolved = current_hub.carnet_requests.resolved.by_votes.includes(:member, :carnet, :rich_text_description).to_a
          render json: { carnet_requests: (open + resolved).map { request_json(_1) } }
        end

        def show
          demande = find_request
          voters = demande.votes.includes(:member).order(:created_at).map { |v| { member_id: v.member_id, name: v.member.display_name, voted_at: v.created_at } }
          render json: { carnet_request: request_json(demande).merge(voters: voters) }
        end

        def fulfill
          demande = find_request
          carnet = current_hub.carnets.published.find_by(id: params[:carnet_id] || params.dig(:carnet_request, :carnet_id))
          return render_error("invalid", :unprocessable_content, messages: [ I18n.t("carnets.admin.requests.flash.choose_carnet") ]) unless carnet

          demande.fulfill!(carnet)
          render json: { carnet_request: request_json(demande) }
        end

        def close
          demande = find_request
          demande.close!
          render json: { carnet_request: request_json(demande) }
        end

        def reopen
          demande = find_request
          demande.reopen!
          render json: { carnet_request: request_json(demande) }
        end

        def destroy
          find_request.destroy!
          head :no_content
        end

        private

        def find_request = current_hub.carnet_requests.find(params[:id])

        def request_json(demande)
          { id: demande.id, title: demande.title, description: demande.description&.body&.to_html.to_s,
            status: demande.status, votes: demande.votes_count,
            requested_by: demande.member && { id: demande.member.id, name: demande.member.display_name },
            carnet: demande.carnet && { id: demande.carnet.id, title: demande.carnet.title },
            resolved_at: demande.resolved_at, created_at: demande.created_at, updated_at: demande.updated_at }
        end
      end
    end
  end
end
