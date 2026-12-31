module Api
  module V1
    module HubSettings
      # 2026-10-23 — Carnets, phase 2 : les DEMANDES de sujets par l'API, miroir
      # de `::HubSettings::NotebookRequestsController` (admins du hub). Les membres
      # les posent et votent dans My Semisto (session Member), que l'API ne sert pas.
      class NotebookRequestsController < BaseController
        def index
          open = current_hub.notebook_requests.unresolved.by_votes.includes(:member, :rich_text_description).to_a
          resolved = current_hub.notebook_requests.resolved.by_votes.includes(:member, :notebook, :rich_text_description).to_a
          render json: { notebook_requests: (open + resolved).map { request_json(_1) } }
        end

        def show
          request = find_request
          voters = request.votes.includes(:member).order(:created_at).map { |v| { member_id: v.member_id, name: v.member.display_name, voted_at: v.created_at } }
          render json: { notebook_request: request_json(request).merge(voters: voters) }
        end

        def fulfill
          request = find_request
          notebook = current_hub.notebooks.published.find_by(id: params[:notebook_id] || params.dig(:notebook_request, :notebook_id))
          return render_error("invalid", :unprocessable_content, messages: [ I18n.t("carnets.admin.requests.flash.choose_carnet") ]) unless notebook

          request.fulfill!(notebook)
          render json: { notebook_request: request_json(request) }
        end

        def close
          request = find_request
          request.close!
          render json: { notebook_request: request_json(request) }
        end

        def reopen
          request = find_request
          request.reopen!
          render json: { notebook_request: request_json(request) }
        end

        def destroy
          find_request.destroy!
          head :no_content
        end

        private

        def find_request = current_hub.notebook_requests.find(params[:id])

        def request_json(request)
          { id: request.id, title: request.title, description: request.description&.body&.to_html.to_s,
            status: request.status, votes: request.votes_count,
            requested_by: request.member && { id: request.member.id, name: request.member.display_name },
            notebook: request.notebook && { id: request.notebook.id, title: request.notebook.title },
            resolved_at: request.resolved_at, created_at: request.created_at, updated_at: request.updated_at }
        end
      end
    end
  end
end
