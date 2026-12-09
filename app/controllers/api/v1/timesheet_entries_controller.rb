module Api
  module V1
    # Parité interface ↔ API — POINTER SES HEURES, et corriger SA ligne.
    #
    # Jumeau de `TimesheetsController` (écran : la page « Rapports » d'un projet
    # et le panneau « Mes heures »). Ce que `POST /recordings` (type Timesheet)
    # ne fait pas, et que l'écran fait :
    #   · la ligne est TOUJOURS celle du porteur du jeton (jamais un `user_id`
    #     de la requête) ;
    #   · les deux refus du projet, lus au MODÈLE (`Timesheet.refus_de_pointage`) :
    #     suivi du temps éteint (422 `time_tracking_disabled`), projet rangé
    #     (422 `project_archived`) ;
    #   · la correction passe par `Timesheet#corriger` (verrou des kilomètres
    #     déjà remboursés #749, titre du recording recalculé #770).
    # Le pointage de groupe d'une réunion reste `POST /recordings/{id}/timesheets`.
    class TimesheetEntriesController < BaseController
      before_action { require_scope!(:projecto) }

      REFUS = { disabled: "time_tracking_disabled", archived: "project_archived" }.freeze

      def create
        project = accessible_projects.find(params.require(:project_id))
        if (refus = Timesheet.refus_de_pointage(project))
          return render_error(REFUS.fetch(refus), :unprocessable_content)
        end

        sheet = Timesheet.new(user: Current.user, **attributs)
        return refuser(sheet) unless sheet.valid?

        recording = Timesheet.compose_for!(project: project, creator: Current.user, sheet: sheet)
        render json: RecordingResource.new(recording.reload).serialize, status: :created
      end

      # L'écran de correction (v2) : la ligne telle que la v1 la montre dans
      # `timesheets#edit`, y compris la phase, que « Mes heures » ne porte pas.
      def show
        recording = mine!
        render json: { timesheet: ligne_json(recording) }
      end

      def update
        recording = mine!
        sheet = recording.recordable
        return refuser(sheet) unless sheet.corriger(corrections(sheet))

        render json: RecordingResource.new(recording.reload).serialize
      end

      private

      # Comme `TimesheetsController#mine!` : la ligne d'un autre n'existe pas.
      def mine!
        recording = visible_recordings.where(recordable_type: "Timesheet").find(params[:id])
        raise ActiveRecord::RecordNotFound unless recording.recordable.user_id == Current.user.id
        recording
      end

      def ligne_json(recording)
        sheet = recording.recordable
        { id: recording.id,
          project: recording.bucket && { id: recording.bucket.id, name: recording.bucket.name },
          worked_on: sheet.worked_on.iso8601,
          hours: sheet.hours.to_f,
          nature: sheet.billable ? (sheet.beyond_package ? "beyond_package" : "billable") : "volunteer",
          kilometers: sheet.kilometers.to_i,
          kilometers_locked: sheet.mileage_claim_id.present?,
          description: sheet.description.presence,
          phase: sheet.phase.presence,
          trashable: sheet.trashable_by?(Current.user) }
      end

      # Le 422 `invalid` habituel, plus `fields` : les attributs fautifs, pour
      # qu'un client pose l'erreur SUR le champ (l'écran v2 « Mes heures »)
      # plutôt qu'en tête de formulaire.
      #
      # Chaque message porte le libellé FRANÇAIS de sa colonne (« Heures : doit
      # être supérieur à 0 »), comme `MyTimesheetsController#message_en_ligne`
      # en v1, et non le nom anglais de l'attribut (« Hours doit… »).
      def refuser(sheet)
        render_error("invalid", :unprocessable_content, messages: messages_lisibles(sheet),
                                                        fields: sheet.errors.attribute_names.map(&:to_s))
      end

      COLONNE = { billable: "nature", beyond_package: "nature" }.freeze

      def messages_lisibles(sheet)
        sheet.errors.map do |erreur|
          next erreur.message if erreur.attribute == :base

          cle = COLONNE.fetch(erreur.attribute, erreur.attribute.to_s)
          libelle = I18n.t("ui.mes_heures_champs.#{cle}", default: Timesheet.human_attribute_name(erreur.attribute))
          "#{libelle} : #{erreur.message}"
        end
      end

      # La même lecture des champs que l'écran : facturable sauf `billable=0`
      # (ou false), « hors forfait » seulement si facturable, kilomètres à 0
      # par défaut.
      def attributs
        facturable = !params.key?(:billable) || ActiveModel::Type::Boolean.new.cast(params[:billable]) != false
        { worked_on: params[:worked_on], hours: params[:hours], billable: facturable,
          description: params[:description], phase: params[:phase],
          kilometers: params[:kilometers].presence || 0,
          beyond_package: facturable && ActiveModel::Type::Boolean.new.cast(params[:beyond_package]).present? }
      end

      # Un PATCH ne réécrit que ce qu'il porte : l'écran renvoie le formulaire
      # entier, un client d'API envoie souvent un seul champ. Les champs absents
      # gardent la valeur de la ligne ; la règle « hors forfait seulement si
      # facturable » se lit sur l'état RÉSULTANT.
      def corrections(sheet)
        champs = %i[worked_on hours billable description phase kilometers beyond_package].select { |k| params.key?(k) }
        attrs = attributs.slice(*champs)
        attrs[:billable] = sheet.billable unless params.key?(:billable)
        attrs[:beyond_package] = sheet.beyond_package unless params.key?(:beyond_package)
        attrs[:beyond_package] &&= attrs[:billable]
        attrs
      end
    end
  end
end
