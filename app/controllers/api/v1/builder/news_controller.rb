module Api
  module V1
    module Builder
      # ISC-1163 (#1184) — LES NOUVEAUTÉS PAR L'API.
      #
      # `?since=<iso8601>` en fait un FLUX : un agent relit ce qui est arrivé
      # depuis son dernier passage sans redemander tout l'historique, et sans
      # doublon. C'est la seule différence avec l'écran, qui lui n'a pas de
      # dernier passage à tenir (il a `builder_news_seen_at`).
      #
      # `delivery_note` sort en HTML — avec ses images. C'est ce que B6 y mettra
      # (les captures de la PR), et un rendu texte brut les effacerait.
      class NewsController < BaseController
        before_action { require_scope!(:projecto) }

        PAGE = 50

        def index
          recordings = ::BuilderNews.delivered(scope: demandes, since: depuis).limit(PAGE).to_a
          render json: { news: recordings.map { |recording| entree(recording) }, since: depuis }
        end

        private

        # Une date illisible est IGNORÉE, pas refusée : `?since=hier` ne doit pas
        # fabriquer une 400 pour un flux de lecture — on rend tout, ce qui est le
        # comportement sans paramètre.
        def depuis
          return nil if params[:since].blank?

          Time.zone.parse(params[:since].to_s)
        rescue ArgumentError
          nil
        end

        def entree(recording)
          demande = recording.recordable
          mot = demande.delivery_comment
          { recording_id: recording.id, title: recording.title, kind: demande.kind,
            delivered_at: demande.delivered_at, delivered_revision: demande.delivered_revision,
            voters_count: demande.votes_count, tags: demande.tags.map(&:name).sort,
            asked_by: { id: recording.creator_id, name: recording.creator&.full_name },
            delivery_note: mot&.recordable&.body&.body&.to_html }
        end

        def demandes = visible_recordings.where(bucket_id: Project.builder.id)
      end
    end
  end
end
