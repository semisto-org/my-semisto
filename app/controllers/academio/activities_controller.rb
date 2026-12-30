module Academio
  # Phase 6b.1 — la lentille Academio. ISC-840 (epic #1013) : la fiche d'une
  # SESSION a quitté la lentille — elle s'ouvre sur la page de son outil
  # « Formation », dans le projet (`training_path`).
  #
  # Refonte, étape 6 (2026-10-16) — « Activités » est désormais le CATALOGUE.
  # Le vocabulaire est celui décidé par Michael le 2026-10-05 : une ACTIVITÉ est
  # une entrée du catalogue (`TrainingType`, 5 à 10 par hub) ; une SESSION est un
  # projet `kind: academy` qui en est une édition datée. La page d'un type
  # (`show`) liste ses sessions et offre « Organiser une session ».
  class ActivitiesController < InterfaceController
    self.interface_key = "academio"

    # 2026-10-28 (Michael) — « Activités » est l'accueil de la lentille, et ce
    # qu'on veut y voir en arrivant, ce sont les SESSIONS : la plupart des types
    # d'activité sont vides, un bloc par type cachait l'essentiel. En tête, la
    # frise de la saison (ex-onglet « Saison ») ; dessous, toutes les sessions,
    # à venir puis passées (repliées). Le catalogue des types a son onglet
    # secondaire (`academio/types`), le Carnet son onglet « Idées ».
    def index
      redirige_vers_react # l'accueil d'Academy est en React (`/app/academy`)
    end

    # La page d'une ACTIVITÉ du catalogue : ses sessions, à venir puis passées
    # (repliées), ses prochaines séances, et le geste « Organiser une session ».
    def show
      @type = current_hub.training_types.find(params[:id])
      redirige_vers_react(id: @type.id) # sa page est en React (`/app/academy/types/:id/sessions`)
    end

    # 2026-10-28 (Michael) — « Ajouter une activité » : d'abord le type (une
    # carte par type du catalogue), puis le formulaire de la session, pré-rempli
    # du gabarit de ce type. Le type voyage dans l'URL : changer de type, c'est
    # revenir aux cartes.
    def new
      redirige_vers_react # « Ajouter une activité » est en React (`/app/academy/sessions/new`)
    end

    def create
      @form = NewSession.new(hub: current_hub, **session_params)
      if (project = @form.save(creator: Current.user))
        redirect_to participant_list_overview_path(project.training_root), notice: t("flash.academio_activities.created")
      else
        @types = current_hub.training_types.order(:name).to_a
        # Sans type valable (forgé, ou d'un autre hub), on revient aux cartes.
        @form.training_type ? load_session_referentials : @form = nil
        render :new, status: :unprocessable_content
      end
    end

    private

    def session_params
      params.require(:session).permit(:training_type_id, :name, :training_location_id, :price_euros, :deposit_euros,
                                      :vat_rate, :max_participants, :registration_mode, :requires_accommodation,
                                      :start_workflow, facilitator_ids: [], days: %i[date starts ends])
            .to_h.symbolize_keys
    end

    # Les lieux compatibles avec le type d'abord ; les animateur·rices de
    # l'annuaire Academy, plus ceux déjà choisis.
    def load_session_referentials
      type_id = @form.training_type_id
      @locations = current_hub.training_locations.order(:name).to_a
                              .partition { |l| l.compatible_training_type_ids.map(&:to_i).include?(type_id) }.flatten
      @facilitator_candidates = Contact.animateurs_proposables(current_hub, @form.facilitator_ids)
      @selected_facilitators = current_hub.contacts.where(id: @form.facilitator_ids).tries_par_nom_affiche
    end
  end
end
