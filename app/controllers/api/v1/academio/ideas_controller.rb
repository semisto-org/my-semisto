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
          %i[audience takeaways].each { |f| require_readable_body!("#{f}_not_editable", f.to_s, params.key?(f), idea.public_send(f)) }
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

        # ── The card of an idea (2027-01-02) ───────────────────────────────────
        # Work on it now; `instead_of` goes back to the reserve when three are
        # already in progress. Whoever starts it carries it, unless someone does.
        def start
          idea = find_idea
          idea.start!(by: Current.user, instead_of: params[:instead_of])
          render json: { idea: serialize(idea) }
        end

        # Gather the duplicates (`idea_ids`) in this idea: it takes what they say
        # and it does not, then they leave the notebook.
        def merge
          others = Current.hub.idea_notes.find(Array(params[:idea_ids]).compact_blank.map(&:to_i).uniq)
          idea = find_idea
          return render_error("nothing_to_merge", :unprocessable_content) if (others - [ idea ]).empty?

          render json: { idea: serialize(idea.absorb!(others)) }
        end

        # A session is created from the idea, which keeps its card.
        def create_session
          rows = params.permit(days: %i[date starts ends])[:days]
          launch = ActiveModel::Type::Boolean.new.cast(params.fetch(:start_workflow, true))
          creation = ::Academio::SessionFromIdea.new(find_idea, days: rows, start_workflow: launch, training_type_id: params[:training_type_id],
                                                                         announce: ActiveModel::Type::Boolean.new.cast(params[:announce]))
          project = creation.save(creator: Current.user)
          return render_error("invalid", :unprocessable_content, messages: creation.errors.full_messages) unless project

          render json: { session: { id: project.id, session_id: project.training_root&.id, url: ::Academio::ReactLinks.session_or_project(project) } },
                 status: :created
        end

        # The interest test of the idea: written the first time, corrected after. Only the
        # keys sent are written; `open` closes or reopens it. The price follows the
        # calculator when it is not given, and no longer moves once someone answered.
        def write_interest_test
          idea = find_idea
          test = idea.interest_test || idea.build_interest_test(AcademyIdeaInterestResource.suggestion(idea).slice(:question, :intro, :periods, :price_cents))
          test.assign_attributes(params.permit(:question, :intro, :price_cents, periods: []))
          test.closed_at = ActiveModel::Type::Boolean.new.cast(params[:open]) ? nil : (test.closed_at || Time.current) if params.key?(:open)
          status = test.new_record? ? :created : :ok
          test.save!
          render json: { interest_test: AcademyIdeaInterestResource.test(test) }, status: status
        end

        private

        def find_idea = Current.hub.idea_notes.find(params[:id])

        # `tags` : un texte « a, b, c » (comme le formulaire) ou un tableau.
        def idea_params(idea = nil)
          attributes = params.permit(*IdeaNote::EDITABLE_ATTRIBUTES, *IdeaNote::CARD_ATTRIBUTES, tags: [], facilitator_ids: [],
                                     program: %i[day starts ends title note])
          %i[notes audience takeaways].each do |field|
            next if attributes[field].blank?

            attributes[field] = RichBodyWithAttachments.resolve(attributes[field].to_s, user: Current.user, hub: Current.hub,
                                                                existing: RichBodyWithAttachments.sgids_of(idea&.public_send(field)))
          end
          if params.key?(:price_estimate)
            estimate = params[:price_estimate].presence && params.require(:price_estimate)
                         .permit(:participants, :margin_percent, :practiced_price_euros, :practiced_price_incl_vat_cents,
                                 lines: %i[kind label per quantity unit_euros unit_cents])
            attributes[:price_estimate] = estimate && PriceEstimate.from(estimate, vat_rate: PriceEstimate::DEFAULT_VAT).to_h
          end
          attributes.to_h
        end

        def serialize(idea)
          {
            id: idea.id, title: idea.title, notes: idea.notes_html, content: idea.content, category: idea.category,
            tags: idea.tags, stage: idea.stage, theme: idea.theme, period: idea.period,
            audience: RichHtml.sanitized_html(idea.audience), takeaways: RichHtml.sanitized_html(idea.takeaways),
            program: idea.program, duration_days: idea.duration_days, facilitator_ids: idea.facilitator_ids, facilitators_note: idea.facilitators_note,
            owner_id: idea.owner_id, training_type_id: idea.training_type_id, training_location_id: idea.training_location_id,
            max_participants: idea.max_participants, price_estimate: (PriceEstimate.for_idea(idea) if idea.price_estimate.present?),
            answered: idea.answered, missing: idea.missing, created_at: idea.created_at, updated_at: idea.updated_at
          }
        end
      end
    end
  end
end
