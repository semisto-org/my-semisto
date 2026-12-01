module Api
  module V1
    module Builder
      # ISC-1154 (#1183) — « MOI AUSSI » PAR L'API.
      #
      # Scope `projecto` : voter est un geste de MEMBRE, pas de bâtisseur. Le
      # seul refus propre au geste — l'auteur qui voterait sa demande — vient du
      # modèle (`BuilderRequest::OwnRequest`) et ressort sous son code plutôt que
      # sous « invalid » : un client qui lit `own_request` sait quoi faire (rien),
      # là où « invalid » ne lui laisse qu'un message à afficher.
      class VotesController < BaseController
        before_action { require_scope!(:projecto) }

        rescue_from BuilderRequest::OwnRequest, with: :own_request

        def create
          recording = demande!(params[:id])
          recording.recordable.vote!(Current.user)
          render json: etat(recording.reload), status: :created
        end

        def destroy
          recording = demande!(params[:id])
          recording.recordable.unvote!(Current.user)
          render json: etat(recording.reload)
        end

        private

        # La réponse dit L'ÉTAT APRÈS le geste, pas « ok » : un client qui voit
        # `voted: true` et `voters_count: 4` n'a pas de second appel à faire pour
        # rafraîchir son bouton.
        def etat(recording)
          demande = recording.recordable
          { recording_id: recording.id, voted: demande.voted_by?(Current.user),
            voters_count: demande.votes_count }
        end

        def own_request = render_error("own_request", :unprocessable_content)
      end
    end
  end
end
