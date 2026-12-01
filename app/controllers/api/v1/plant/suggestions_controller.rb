module Api
  module V1
    module Plant
      # ISC-803/804, ISC-1491→1502 — le guichet des propositions de Nova, par
      # l'API. Le miroir de `Planto::SuggestionsController` : LIRE est ouvert à
      # tout jeton (c'est la transparence du travail en cours, comme l'espace
      # « À valider ») ; TRANCHER exige le scope `planto`, parce que trancher
      # engage le catalogue.
      #
      #   POST …/{id}/accept       → `Plant::Suggestion#accept!` (la valeur part
      #     dans la fiche, l'Event porte le nom du relecteur) ; une valeur que la
      #     fiche refuse → 422 `invalid`
      #   POST …/{id}/reject       → `Plant::Suggestion#reject!`
      #   POST …/accept_confident  → `Plant::Suggestion.accept_confident!`, dans le
      #     filtre `field` / `kind` — chaque acceptation passe par `accept!`
      #
      # Une proposition déjà revue n'est plus « en attente » : 404.
      class SuggestionsController < BaseController
        PER_PAGE = 100

        before_action -> { require_scope!(:planto) }, only: %i[accept reject accept_confident]

        def index
          scope = filtered.includes(:target).order(Arel.sql("confidence DESC NULLS LAST"), :id)
          page, meta = paginate(scope)
          render json: { suggestions: page.map { |s| suggestion_json(s) },
                         confident_count: filtered.confident.count, meta: meta }
        end

        def accept
          suggestion = ::Plant::Suggestion.pending.find(params[:id])
          suggestion.accept!(by: Current.user)
          render json: { suggestion: suggestion_json(suggestion.reload) }
        end

        def reject
          suggestion = ::Plant::Suggestion.pending.find(params[:id])
          suggestion.reject!(by: Current.user)
          render json: { suggestion: suggestion_json(suggestion.reload) }
        end

        def accept_confident
          accepted, refused = ::Plant::Suggestion.accept_confident!(filtered, by: Current.user)
          render json: { accepted: accepted, refused: refused }
        end

        private

        def filtered
          ::Plant::Suggestion.pending.merge(::Plant::Suggestion.filtered(field: params[:field], kind: params[:kind]))
        end

        def suggestion_json(suggestion)
          {
            id: suggestion.id, status: suggestion.status, kind: suggestion.kind,
            field: suggestion.field, value: suggestion.value, previous_value: suggestion.previous_value,
            confidence: suggestion.confidence&.to_f, source: suggestion.source,
            source_url: suggestion.source_url, excerpt: suggestion.excerpt,
            target_type: suggestion.target_type, target_id: suggestion.target_id,
            target_name: suggestion.target.try(:latin_name),
            created_at: suggestion.created_at, reviewed_at: suggestion.reviewed_at
          }
        end
      end
    end
  end
end
