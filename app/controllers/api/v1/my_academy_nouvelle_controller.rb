module Api
  module V1
    # v2 : « Ajouter une activité » (la nouvelle session) de l'Academy en React,
    # `/app/academy/nouvelle`, dans le hub courant.
    #
    # La garde est celle de l'écran v1 (`Academio::ActivitiesController#new` et
    # `#create`, `InterfaceController` → grant `academio`) : le scope `academio`
    # d'`Api::V1::Academio::BaseController`, jeton ∩ grant réel dans ce hub, relu
    # à chaque requête. L'écriture par cookie exige la même origine (BaseController).
    #
    # La création passe par `Academio::NewSession`, le service de la v1 : mêmes
    # effets (projet academy, outils par défaut, liste Formation et tarifs du
    # gabarit, séances au Calendrier, prix de base, workflow lancé si demandé).
    class MyAcademyNouvelleController < Academio::BaseController
      # Le formulaire : les types du catalogue et, quand `type` désigne un type du
      # hub, le formulaire pré-rempli de son gabarit, les lieux (compatibles
      # d'abord) et les animateur·rices proposables (annuaire Academy).
      def show
        type = params[:type].present? ? Current.hub.training_types.find_by(id: params[:type]) : nil
        form = type && ::Academio::NewSession.for_type(Current.hub, type)
        render json: AcademyNouvelleResource.new(form, params: { hub: Current.hub }).serialize
      end

      # Crée la session. 201 { id (projet), session_id (liste Formation), url (v2) },
      # ou 422 `invalid` avec les messages du formulaire v1.
      def create
        form = ::Academio::NewSession.new(hub: Current.hub, **session_params)
        project = form.save(creator: Current.user)
        return render_error("invalid", :unprocessable_content, messages: form.errors.full_messages) unless project

        racine = project.training_root
        render json: { session: { id: project.id, session_id: racine&.id,
                                  url: racine ? "/app/academy/sessions/#{racine.id}" : project_path(project) } },
               status: :created
      end

      private

      def session_params
        attrs = params.require(:session).permit(:training_type_id, :name, :training_location_id, :price_euros, :deposit_euros,
                                                :vat_rate, :max_participants, :registration_mode, :requires_accommodation,
                                                :start_workflow, facilitator_ids: [], days: %i[date starts ends])
                      .to_h.symbolize_keys
        # Isolation : un animateur est un contact DE CE HUB, jamais un id forgé.
        attrs[:facilitator_ids] = Current.hub.contacts.where(id: Array(attrs[:facilitator_ids])).pluck(:id) if attrs.key?(:facilitator_ids)
        attrs
      end
    end
  end
end
