module Api
  module V1
    module Builder
      # ISC-1163 (#1184) — « RÉSOLU POUR TOI ? » PAR L'API.
      #
      # Scope `projecto` et NON `builder` : répondre est le geste de l'auteur,
      # qui n'est presque jamais bâtisseur. La garde d'identité vient du modèle
      # (`NotTheAuthor`) — le scope dit « ce jeton peut parler du produit », le
      # modèle dit « mais pas à la place de quelqu'un d'autre ».
      class ResolutionsController < BaseController
        before_action { require_scope!(:projecto) }

        rescue_from BuilderRequest::NotTheAuthor, with: :not_the_author
        rescue_from BuilderRequest::TransitionNotAllowed, with: :not_delivered

        def create
          recording = demande!(params[:id])
          demande = recording.recordable
          if ActiveModel::Type::Boolean.new.cast(params[:resolved])
            demande.confirm_resolution!(by: Current.user)
          else
            demande.reject_resolution!(by: Current.user, comment: params[:comment].presence)
          end
          render json: { recording: RecordingResource.new(recording.reload).serializable_hash }
        end

        private

        def not_the_author = render_error("not_the_author", :forbidden)

        def not_delivered(error)
          depuis, = error.message.to_s.split("→")
          render_error("transition_not_allowed", :unprocessable_content, from: depuis, to: "resolution")
        end
      end
    end
  end
end
