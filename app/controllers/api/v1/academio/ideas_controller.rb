module Api
  module V1
    module Academio
      # Parité interface ↔ API (2026-10-05) — le CARNET D'IDÉES d'activités du hub,
      # jumeau de `::Academio::IdeasController` : lire, noter, corriger, retirer,
      # et PROMOUVOIR — l'idée devient une activité du catalogue (`IdeaNote#promote!`,
      # le même geste que l'écran : un TrainingType, l'idée quitte le carnet). Même garde que l'écran : le grant `academio`.
      class IdeasController < BaseController
        # Les notes gardent leurs fichiers joints (l'éditeur de l'écran) : gardés,
        # neufs (envoi direct) ou retirés, comme les notes d'un type d'activité.
        rescue_from ApiDirectUpload::Refused do |e|
          render_error(e.code, :unprocessable_content, field: "notes")
        end

        def index
          # 2026-10-07 — mêmes recherche et filtres que l'écran.
          ideas = Current.hub.idea_notes
          ideas = ideas.search_query(params[:q]) if params[:q].present?
          ideas = ideas.in_category(params[:category]) if params[:category].present?
          ideas = ideas.taguees(params[:tag]) if params[:tag].present?
          ideas = ideas.order(updated_at: :desc)
          render json: { ideas: ideas.map { |idea| serialize(idea) } }
        end

        def create
          idea = Current.hub.idea_notes.create!(idea_params)
          render json: { idea: serialize(idea) }, status: :created
        end

        def update
          idea = find_idea
          require_readable_body!("notes_not_editable", "notes", params.key?(:notes), idea.notes)
          idea.update!(idea_params(idea))
          render json: { idea: serialize(idea) }
        end

        def destroy
          find_idea.destroy
          head :no_content
        end

        def promote
          # Refonte, étape 6 (2026-10-17) — l'activité est une entrée du catalogue
          # (un type d'activité, cf. /academio/types), plus une session.
          activity = find_idea.promote!(name: params[:name])
          render json: { activity_type: { id: activity.id, name: activity.name, color: activity.color } }, status: :created
        end

        private

        def find_idea = Current.hub.idea_notes.find(params[:id])

        # `tags` : un texte « a, b, c » (comme le formulaire) ou un tableau.
        def idea_params(idea = nil)
          attributes = params.permit(*IdeaNote::EDITABLE_ATTRIBUTES, tags: [])
          if attributes[:notes].present?
            attributes[:notes] = RichBodyWithAttachments.resolve(attributes[:notes].to_s, user: Current.user, hub: Current.hub,
                                                              existing: RichBodyWithAttachments.sgids_of(idea&.notes))
          end
          attributes
        end

        def serialize(idea)
          {
            id: idea.id, title: idea.title, notes: idea.notes_html, content: idea.content, category: idea.category,
            tags: idea.tags, created_at: idea.created_at, updated_at: idea.updated_at
          }
        end
      end
    end
  end
end
